using System;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace Maj3Clics
{
    /// <summary>Le texte de « Copier le détail » : de quoi comprendre un échec sans ouvrir le journal.</summary>
    public static class Report
    {
        const int Max = 20000;

        public static string Build(string what, UpdateItem it, string reason, string log)
        {
            var sb = new StringBuilder();
            Action<string, string> line = (name, value) => { if (!string.IsNullOrWhiteSpace(value)) sb.AppendLine(name + " : " + value); };
            sb.AppendLine("MAJ 3 Clics " + typeof(Report).Assembly.GetName().Version.ToString(3) + " pour Windows, détail d'un échec");
            line("Date", DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"));
            line("Windows", WindowsName());
            line("Action", what);
            line("Élément", it.Title);
            line("Identifiant", it.Tag as string);
            line("Version installée", it.Current);
            line("Version proposée", it.Available);
            line("Source", it.Group + (it.Note.Length > 0 ? ", " + it.Note : ""));
            line("Résultat", reason);
            sb.AppendLine().AppendLine("Journal de cette action :").Append(Clean(log, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)));
            return sb.ToString();
        }

        /// <summary>Retire les barres d'avancement de winget et le nom de session, qui n'aident personne. Garde la fin si c'est trop long.</summary>
        public static string Clean(string log, string profile)
        {
            var lines = log.Replace("\r\n", "\n").Split('\n').Select(l => l.Split('\r').Last().TrimEnd())
                .Where(l => !Regex.IsMatch(l, @"^[\s\-\\|/]*$|[█▒░▓]"));
            var text = string.Join(Environment.NewLine, lines);
            if (!string.IsNullOrEmpty(profile)) text = Regex.Replace(text, Regex.Escape(profile), "%USERPROFILE%", RegexOptions.IgnoreCase);
            return text.Length > Max ? "[début coupé]" + Environment.NewLine + text.Substring(text.Length - Max) : text;
        }

        static string WindowsName()
        {
            try
            {
                const string key = @"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion";
                Func<string, object> get = name => Microsoft.Win32.Registry.GetValue(key, name, "");
                int.TryParse(get("CurrentBuildNumber") as string, out int build);
                return (build >= 22000 ? "11" : "10") + " " + get("DisplayVersion") + ", build " + build + "." + get("UBR");
            }
            catch (Exception) { return Environment.OSVersion.VersionString; }
        }
    }
}
