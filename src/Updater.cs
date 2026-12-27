using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using Microsoft.Win32;

namespace Maj3Clics
{
    /// <summary>Cherche une nouvelle version de MAJ 3 Clics sur GitHub et l'installe à la demande.</summary>
    public static class Updater
    {
        public const string Site = "https://github.com/BinaryRulez/MAJ-3-Clics", SettingsKey = @"Software\MAJ-3-Clics";
        const string ExeName = "MAJ-3-Clics.exe", Prefix = "MAJ-3-Clics-update-";

        public static Version Current { get { var v = typeof(Updater).Assembly.GetName().Version; return new Version(v.Major, v.Minor, v.Build); } }

        /// <summary>Recherche quotidienne, activée d'office.</summary>
        public static bool Daily
        {
            get { using (var k = Registry.CurrentUser.OpenSubKey(SettingsKey)) return !(k?.GetValue("AutoUpdate") is int v) || v != 0; }
            set { using (var k = Registry.CurrentUser.CreateSubKey(SettingsKey)) k.SetValue("AutoUpdate", value ? 1 : 0); }
        }

        /// <summary>La version plus récente, ou null.</summary>
        public static Version Check()
        {
#if DEMO
            return null;
#else
            var request = (HttpWebRequest)WebRequest.Create(Site + "/releases/latest");
            request.AllowAutoRedirect = false; // l'adresse vers laquelle GitHub renvoie finit par la version
            request.UserAgent = "MAJ-3-Clics"; request.Timeout = 20000;
            using (var response = request.GetResponse())
            {
                var address = response.Headers["Location"] ?? "";
                if (address.EndsWith("/releases", StringComparison.Ordinal)) return null; // rien n'est publié
                var latest = ParseVersion(address);
                if (latest == null) throw new InvalidDataException("Réponse inattendue de GitHub.");
                Log.Write("MAJ 3 Clics : version " + Current + ", dernière version " + latest);
                return latest > Current ? latest : null;
            }
#endif
        }

        public static Version ParseVersion(string address)
        {
            address = address ?? "";
            return Version.TryParse(address.Substring(address.LastIndexOf('/') + 1).TrimStart('v'), out var v) && v.Build >= 0 ? v : null;
        }

        /// <summary>L'empreinte de l'exe dans SHA256SUMS.txt, ou null.</summary>
        public static string ParseHash(string sums) =>
            sums.Split('\n').Select(l => l.Trim()).FirstOrDefault(l => l.EndsWith("  " + ExeName, StringComparison.Ordinal))?.Split(' ')[0];

        /// <param name="folder">Le dossier d'installation : aucun programme ordinaire ne peut y changer le fichier avant son lancement en administrateur.</param>
        public static string Download(Version version, string folder)
        {
            var file = Path.Combine(folder, Prefix + version + ".exe");
            var address = Site + "/releases/download/v" + version + "/";
            using (var client = new WebClient())
            {
                client.DownloadFile(address + ExeName, file);
                var expected = ParseHash(client.DownloadString(address + "SHA256SUMS.txt"));
                if (!string.Equals(expected, Hash(file), StringComparison.OrdinalIgnoreCase))
                {
                    File.Delete(file);
                    throw new InvalidDataException("Le fichier téléchargé est abîmé.");
                }
            }
            return file;
        }

        /// <summary>La nouvelle version ferme celle-ci, prend sa place, puis s'ouvre.</summary>
        public static void Launch(string file) => Process.Start(new ProcessStartInfo(file, "--install") { UseShellExecute = false })?.Dispose();

        /// <summary>Efface ce que la dernière mise à jour a laissé.</summary>
        public static void CleanUp(string folder)
        {
            try { if (Directory.Exists(folder)) foreach (var f in Directory.GetFiles(folder, Prefix + "*.exe")) File.Delete(f); }
            catch (IOException) { } // encore ouvert : la prochaine fois
            catch (UnauthorizedAccessException) { }
        }

        static string Hash(string file)
        {
            using (var sha = SHA256.Create()) using (var s = File.OpenRead(file)) return BitConverter.ToString(sha.ComputeHash(s)).Replace("-", "");
        }
    }
}
