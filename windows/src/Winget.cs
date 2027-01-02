using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace Maj3Clics
{
    /// <summary>Applications classiques, via winget (outil officiel Microsoft).</summary>
    public sealed class WingetProvider : IProvider, IUninstaller
    {
        public string Name => "Applications";
        const string Common = " --source winget --accept-source-agreements --disable-interactivity";

        static string Exe
        {
            get
            {
                var alias = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    @"Microsoft\WindowsApps\winget.exe");
                return File.Exists(alias) ? alias : "winget.exe";
            }
        }

        public List<UpdateItem> Scan()
        {
            ProcessResult r;
            try { r = Runner.Run(Exe, "upgrade" + Common, 5); }
            catch (Win32Exception) { throw new InvalidOperationException("winget est absent : installe « Programme d'installation d'application » depuis le Microsoft Store."); }

            Log.Write("winget upgrade :" + Environment.NewLine + r.Output);
            var rows = WingetTable.Parse(r.Output);
            // Aucun résultat donne aussi un code non nul : « rien trouvé » n'est pas une erreur.
            if (rows.Count == 0 && r.ExitCode != 0 && (uint)r.ExitCode != 0x8A150014 && (uint)r.ExitCode != 0x8A15002B)
                throw new InvalidOperationException("winget a répondu 0x" + r.ExitCode.ToString("X8") + ".");

            List<string> full = null;
            var items = new List<UpdateItem>();
            foreach (var row in rows)
            {
                var id = row.Id;
                if (id.EndsWith("…"))
                {
                    if (full == null) full = ExportIds();
                    var hits = full.Where(x => x.StartsWith(id.TrimEnd('…'), StringComparison.OrdinalIgnoreCase)).Distinct().ToList();
                    if (hits.Count != 1) { Log.Write("Identifiant coupé non résolu : " + id); id = null; }
                    else id = hits[0];
                }
                items.Add(new UpdateItem
                {
                    Group = Name, Title = row.Name, Current = row.Version, Available = row.Available, Tag = id,
                    Installable = id != null, Selected = id != null && !row.Explicit && !row.Version.StartsWith("<"),
                    Note = id == null ? "Identifiant illisible, à mettre à jour depuis l'application"
                         : row.Version.StartsWith("<") ? "Version non confirmée" : row.Explicit ? "Se met à jour seule d'habitude" : "winget"
                });
            }
            return items;
        }

        static List<string> ExportIds()
        {
            var tmp = Path.GetTempFileName();
            try
            {
                Runner.Run(Exe, "export -o \"" + tmp + "\"" + Common, 5);
                return Regex.Matches(File.ReadAllText(tmp), "\"PackageIdentifier\"\\s*:\\s*\"([^\"]+)\"")
                    .Cast<Match>().Select(m => m.Groups[1].Value).ToList();
            }
            catch (IOException) { return new List<string>(); }
            finally { try { File.Delete(tmp); } catch (IOException) { } }
        }

        public Result Install(UpdateItem item, Action<string, int> progress)
        {
            var id = (string)item.Tag;
            if (!SafeId(id)) return new Result(State.Failed, "Identifiant refusé");
            progress("Installation", -1);
            var r = Runner.Run(Exe, "upgrade --id " + id + " --exact --silent --accept-package-agreements" + Common, 30);
            if (r.ExitCode != 0) Log.Write(r.Output);
            return Explain(r.ExitCode);
        }

        static bool SafeId(string id) => id != null && Regex.IsMatch(id, @"^[\w.+\-]+$");

        // ---------- Désinstallation ----------

        const uint NotFound = 0x8A150014;

        /// <summary>winget lui-même reste : sans lui, plus aucune application ne se mettrait à jour ici.</summary>
        public bool CanUninstall(UpdateItem item) => SafeId(item.Tag as string) && !Regex.IsMatch((string)item.Tag, @"^Microsoft\.(Desktop)?AppInstaller", RegexOptions.IgnoreCase);

        public bool IsShared(UpdateItem item) => IsSharedId(item.Tag as string ?? "");
        public static bool IsSharedId(string id) => Regex.IsMatch(id,
            @"^Microsoft\.(VCRedist|VCLibs|DotNet|WindowsAppRuntime|EdgeWebView2|UI\.Xaml|DirectX|XNARedist)|^Oracle\.Java|\.JRE(\.|$)|^EclipseAdoptium\.", RegexOptions.IgnoreCase);

        public Result Uninstall(UpdateItem item, Action<string> progress)
        {
            if (!CanUninstall(item)) return new Result(State.Failed, "Désinstallation refusée");
            var id = (string)item.Tag;
            string args = "uninstall --id " + id + " --exact --silent" + Common;
            var before = new HashSet<int>(Windowed());
            progress("Désinstallation, suis sa fenêtre si elle s'ouvre");
            using (var tree = new ProcessTree())
            {
                var r = Runner.Run(Exe, args, 30, true, tree);
                int code = r.ExitCode;
                if (code != 0) Log.Write(r.Output);
                // Installé pour un seul utilisateur : winget refuse en administrateur.
                if (NeedsUser(code)) code = AsUser.Run("\"" + Exe + "\" " + args, 30, tree);

                // Certains désinstalleurs rendent la main tout de suite et travaillent encore plusieurs minutes sans fenêtre
                // (Logi Options+ : deux minutes). On attend la fin de tout ce qui a été lancé ; seule la liste de winget fait foi.
                var clock = Stopwatch.StartNew();
                var calm = Stopwatch.StartNew();
                while (true)
                {
                    var gone = Gone(id);
                    if (gone == true) return (uint)code == 0x8A150109 || (uint)code == 0x8A15010B
                        ? new Result(State.NeedsReboot, "Désinstallé, redémarrage nécessaire") : new Result(State.Done, "Désinstallé");
                    bool working = tree.Running > 0 || Windowed().Any(p => !before.Contains(p));
                    if (working) calm.Restart();
                    progress(working ? "Désinstallation, encore quelques minutes" : "Vérification");
                    if (clock.Elapsed.TotalMinutes > 15) return new Result(State.Failed, "Pas encore fini, relance une recherche plus tard");
                    if (gone == null && calm.Elapsed.TotalSeconds > 30) return new Result(State.Failed, "Désinstallation non vérifiée, relance une recherche");
                    if (calm.Elapsed.TotalSeconds > (code == 0 ? 30 : 5)) return new Result(State.Failed, ExplainUninstall(code));
                    Thread.Sleep(working ? 5000 : 2000);
                }
            }
        }

        static bool NeedsUser(int code) => (uint)code == 0x8A15007D || (uint)code == 0x8A150056;

        /// <summary>Vrai si le programme n'est plus installé, nul si winget n'a pas su répondre.</summary>
        static bool? Gone(string id)
        {
            uint code = (uint)Runner.Run(Exe, "list --id " + id + " --exact" + Common, 5).ExitCode;
            return code == NotFound ? true : code == 0 ? false : (bool?)null;
        }

        /// <summary>Les programmes qui ont une fenêtre ouverte.</summary>
        static List<int> Windowed()
        {
            var list = new List<int>();
            foreach (var p in Process.GetProcesses())
                using (p)
                    try { if (p.MainWindowHandle != IntPtr.Zero) list.Add(p.Id); }
                    catch (InvalidOperationException) { } // terminé entre-temps
                    catch (Win32Exception) { }
            return list;
        }

        /// <summary>Pourquoi le programme est toujours là.</summary>
        public static string ExplainUninstall(int exitCode)
        {
            switch ((uint)exitCode)
            {
                case 0: return "Toujours installé : désinstallation annulée ou inachevée";
                case 0x8A150030: return "Toujours installé : annulé, ou refusé par son désinstalleur";
                case 0x8A150016: return "Plusieurs versions installées, à retirer dans Paramètres";
                case 0x8A15002F: return "Pas de désinstalleur, à retirer dans Paramètres";
                case 0x8A150101: case 0x8A150103: case 0x8A150111: return "Ferme l'application, puis réessaie";
                case 0x8A150102: return "Une autre installation est en cours";
                case 0x8A15010C: return "Désinstallation annulée";
                case 0x8A150056: case 0x8A15007D: return "Refuse le mode administrateur, à retirer dans Paramètres";
                default: return "Toujours installé, échec winget 0x" + ((uint)exitCode).ToString("X8");
            }
        }

        public static Result Explain(int exitCode)
        {
            switch ((uint)exitCode)
            {
                case 0: return new Result(State.Done, "À jour");
                case 0x8A150109: case 0x8A15010B: return new Result(State.NeedsReboot, "Installé, redémarrage nécessaire");
                case 0x8A15010A: return new Result(State.Failed, "Redémarre le PC, puis relance");
                case 0x8A150101: case 0x8A150103: case 0x8A150111: return new Result(State.Failed, "Ferme l'application, puis relance");
                case 0x8A150102: return new Result(State.Failed, "Une autre installation est en cours");
                case 0x8A150105: return new Result(State.Failed, "Disque plein");
                case 0x8A150107: return new Result(State.Failed, "Pas de connexion Internet");
                case 0x8A150056: return new Result(State.Skipped, "Refuse le mode administrateur, à faire depuis l'application");
                case 0x8A15002B: case 0x8A15004F: case 0x8A15010D: return new Result(State.Skipped, "Déjà à jour ou non applicable");
                default: return new Result(State.Failed, "Échec winget 0x" + ((uint)exitCode).ToString("X8"));
            }
        }
    }

    public sealed class WingetRow { public string Name, Id, Version, Available; public bool Explicit; }

    /// <summary>winget ne sait pas sortir du JSON : on lit son tableau par position de colonne, quelle que soit la langue.</summary>
    public static class WingetTable
    {
        public static List<WingetRow> Parse(string output)
        {
            var rows = new List<WingetRow>();
            // Une barre d'attente se réécrit avec \r : seul le dernier morceau compte.
            var lines = output.Replace("\r\n", "\n").Split('\n')
                .Select(l => Widen(l.TrimEnd('\r').Split('\r').Last())).ToArray();
            int table = 0;
            for (int i = 1; i < lines.Length; i++)
            {
                if (!Regex.IsMatch(lines[i], @"^-{10,}\s*$")) continue;
                var cols = Regex.Matches(lines[i - 1], @"\S+").Cast<Match>().Select(m => m.Index).ToArray();
                if (cols.Length < 4) continue;
                table++;
                for (i++; i < lines.Length && lines[i].Trim().Length > 0; i++)
                {
                    var l = lines[i];
                    if (i + 1 < lines.Length && Regex.IsMatch(lines[i + 1], @"^-{10,}\s*$")) { break; }
                    // Une vraie ligne a un espace juste avant chaque colonne ; les phrases de bas de tableau, non.
                    if (l.Length <= cols[3] || cols.Skip(1).Take(3).Any(c => l[c - 1] != ' ' || l[c] == ' ')) continue;
                    var row = new WingetRow
                    {
                        Name = Cut(l, cols[0], cols[1]), Id = Cut(l, cols[1], cols[2]),
                        Version = Cut(l, cols[2], cols[3]),
                        Available = Cut(l, cols[3], cols.Length > 4 ? cols[4] : l.Length),
                        Explicit = table > 1
                    };
                    if (row.Id.Contains(" ") || row.Available.Contains(" ") || !row.Available.Any(char.IsDigit)) continue;
                    rows.Add(row);
                }
            }
            return rows;
        }

        static string Cut(string s, int from, int to) =>
            s.Substring(from, Math.Min(to, s.Length) - from).Replace("\0", "").Trim();

        /// <summary>Les caractères asiatiques occupent deux colonnes : on en réserve une deuxième.</summary>
        static string Widen(string s)
        {
            var sb = new StringBuilder(s.Length);
            foreach (var c in s)
            {
                sb.Append(c);
                if ((c >= 0x1100 && c <= 0x115F) || (c >= 0x2E80 && c <= 0xA4CF) || (c >= 0xAC00 && c <= 0xD7A3) ||
                    (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFE30 && c <= 0xFE6F) || (c >= 0xFF00 && c <= 0xFF60)) sb.Append('\0');
            }
            return sb.ToString();
        }
    }
}
