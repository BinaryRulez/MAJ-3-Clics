using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Security.AccessControl;
using System.Security.Cryptography.X509Certificates;
using System.Security.Principal;
using System.Text;
using System.Threading;

namespace Maj3Clics
{
    public enum State { Waiting, Running, Done, NeedsReboot, Skipped, Failed }

    public sealed class UpdateItem
    {
        public string Group = "";
        public string Title = "";
        public string Current = "";
        public string Available = "";
        public string Note = "";
        /// <summary>Coché d'office.</summary>
        public bool Selected = true;
        /// <summary>Faux : ligne d'information, jamais installée par l'appli.</summary>
        public bool Installable = true;
        /// <summary>BIOS : à activer soi-même, installé en dernier.</summary>
        public bool Firmware;
        /// <summary>Rang d'installation : 0 normal, 1 BIOS, puis Wi-Fi et Bluetooth, qui peuvent couper la connexion.</summary>
        public int Order;
        public object Tag;
        public State State = State.Waiting;
        public string Message = "";
        /// <summary>Vrai quand la mise à jour ou la désinstallation a échoué : Message dit pourquoi, et on peut réessayer.</summary>
        public bool Problem;
        /// <summary>Après un échec, le texte de « Copier le détail » ; sinon nul.</summary>
        public string Detail;
        /// <summary>Désinstallation en cours ou en attente : ligne grisée, hors des mises à jour.</summary>
        public bool Removing;
    }

    public sealed class Result
    {
        public State State;
        public string Message;
        public Result(State s, string m) { State = s; Message = m; }
    }

    public interface IProvider
    {
        string Name { get; }
        List<UpdateItem> Scan();
        /// <param name="progress">Texte court, pourcentage (-1 si inconnu).</param>
        Result Install(UpdateItem item, Action<string, int> progress);
    }

    /// <summary>Une source dont les éléments sont des programmes, qu'on peut donc retirer du PC.</summary>
    public interface IUninstaller
    {
        bool CanUninstall(UpdateItem item);
        /// <summary>Vrai pour un composant dont d'autres programmes ont besoin.</summary>
        bool IsShared(UpdateItem item);
        /// <returns>Done ou NeedsReboot seulement si le programme est bien parti.</returns>
        Result Uninstall(UpdateItem item, Action<string> progress);
    }

    public static class Log
    {
        static readonly object Gate = new object();
        /// <summary>Copie de ce que ce fil d'exécution écrit, pour le détail d'un échec.</summary>
        [ThreadStatic] public static StringBuilder Copy;
        public static readonly string Folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "MAJ-3-Clics");
        public static readonly string FilePath = Path.Combine(Folder, "journal.txt");

        public static void Write(string text)
        {
            var copy = Copy;
            try
            {
                lock (Gate)
                {
                    copy?.AppendLine(DateTime.Now.ToString("HH:mm:ss") + "  " + text);
                    Directory.CreateDirectory(Folder);
                    File.AppendAllText(FilePath,
                        DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + text + Environment.NewLine, Encoding.UTF8);
                }
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    public sealed class ProcessResult { public int ExitCode; public string Output; }

    public static class Runner
    {
        /// <summary>Lance un programme sans fenêtre et rend sa sortie.</summary>
        public static ProcessResult Run(string exe, string args, int timeoutMinutes, bool capture = true, ProcessTree tree = null)
        {
            Log.Write("Commande : " + exe + " " + args);
            var psi = new ProcessStartInfo(exe, args)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = capture,
                RedirectStandardError = capture
            };
            if (capture) { psi.StandardOutputEncoding = Encoding.UTF8; psi.StandardErrorEncoding = Encoding.UTF8; }

            var sb = new StringBuilder();
            using (var p = new Process { StartInfo = psi })
            {
                if (capture)
                {
                    p.OutputDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                    p.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                }
                p.Start();
                tree?.Add(p.Id);
                if (capture) { p.BeginOutputReadLine(); p.BeginErrorReadLine(); }
                // On n'interrompt jamais un installeur : on arrête seulement de l'attendre.
                if (!p.WaitForExit(timeoutMinutes * 60000))
                    throw new TimeoutException("Toujours en cours après " + timeoutMinutes + " minutes.");
                // Courte attente bornée : un programme enfant peut garder la sortie ouverte.
                if (capture) Thread.Sleep(300);
                string text;
                lock (sb) text = sb.ToString();
                Log.Write("Code de sortie : 0x" + p.ExitCode.ToString("X8"));
                return new ProcessResult { ExitCode = p.ExitCode, Output = text };
            }
        }
    }

    public static class Web
    {
        static readonly HttpClient Client = Create();

        static HttpClient Create()
        {
            var c = new HttpClient { Timeout = TimeSpan.FromSeconds(40) };
            c.DefaultRequestHeaders.UserAgent.ParseAdd("MAJ-3-Clics/1.0");
            return c;
        }

        public static string GetString(string url) => Client.GetStringAsync(url).GetAwaiter().GetResult();

        public static byte[] GetBytes(string url) => Client.GetByteArrayAsync(url).GetAwaiter().GetResult();

        public static bool HostAllowed(Uri u, string domain) =>
            u.Scheme == Uri.UriSchemeHttps &&
            (u.Host.Equals(domain, StringComparison.OrdinalIgnoreCase) ||
             u.Host.EndsWith("." + domain, StringComparison.OrdinalIgnoreCase));

        /// <summary>Télécharge dans un dossier où seuls les administrateurs peuvent écrire.</summary>
        public static string Download(string url, string domain, Action<string, int> progress)
        {
            var uri = new Uri(url);
            if (!HostAllowed(uri, domain)) throw new InvalidOperationException("Adresse non officielle refusée : " + uri.Host);
            var target = Path.Combine(SecureFolder(), Path.GetFileName(uri.LocalPath));
            Log.Write("Téléchargement : " + url);

            using (var resp = Client.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead).GetAwaiter().GetResult())
            {
                resp.EnsureSuccessStatusCode();
                if (!HostAllowed(resp.RequestMessage.RequestUri, domain))
                    throw new InvalidOperationException("Redirection non officielle refusée.");
                long total = resp.Content.Headers.ContentLength ?? -1, got = 0;
                using (var input = resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult())
                using (var output = new FileStream(target, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    var buf = new byte[1 << 17];
                    int n, last = -1;
                    while (true)
                    {
                        var read = input.ReadAsync(buf, 0, buf.Length);
                        if (!read.Wait(60000)) throw new TimeoutException("Téléchargement bloqué, vérifie ta connexion.");
                        if ((n = read.Result) == 0) break;
                        output.Write(buf, 0, n);
                        got += n;
                        int pct = total > 0 ? (int)(got * 100 / total) : -1;
                        if (pct != last) { last = pct; progress("Téléchargement " + (got >> 20) + " Mo", pct); }
                    }
                }
                if (total > 0 && got != total) throw new IOException("Téléchargement incomplet.");
            }
            return target;
        }

        static string SecureFolder()
        {
            var sec = new DirectorySecurity();
            sec.SetAccessRuleProtection(true, false);
            foreach (var sid in new[] { WellKnownSidType.BuiltinAdministratorsSid, WellKnownSidType.LocalSystemSid })
                sec.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(sid, null), FileSystemRights.FullControl,
                    InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Temp", "MAJ3-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir, sec);
            return dir;
        }

        public static void Cleanup(string file)
        {
            try { Directory.Delete(Path.GetDirectoryName(file), true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    public static class Signature
    {
        /// <summary>Signature Windows valide ET éditeur attendu, sinon exception.</summary>
        public static void Require(string file, string organisation)
        {
            uint code = Native.VerifySignature(file);
            if (code != 0) throw new InvalidOperationException("Signature invalide (0x" + code.ToString("X8") + "), fichier refusé.");
            using (var cert = new X509Certificate2(X509Certificate.CreateFromSignedFile(file)))
                if (!IsPublisher(cert.SubjectName.Format(true), organisation))
                    throw new InvalidOperationException("Éditeur inattendu, fichier refusé : " + cert.Subject);
            Log.Write("Signature valide : " + organisation);
        }

        /// <param name="subjectLines">Sujet du certificat, un champ par ligne.</param>
        public static bool IsPublisher(string subjectLines, string organisation)
        {
            foreach (var line in subjectLines.Split('\n'))
                if (line.Trim().Trim('"').Replace("\"", "").Equals("O=" + organisation, StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }
    }
}
