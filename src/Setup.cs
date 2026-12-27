using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace Maj3Clics
{
    /// <summary>
    /// Une seule question de Windows, à l'installation. Ensuite deux tâches planifiées lancent l'appli avec les droits
    /// administrateur. C'est pour cela qu'elle va dans Program Files : aucun programme ordinaire ne peut y remplacer le .exe.
    /// </summary>
    static class Setup
    {
        public const string Name = "MAJ 3 Clics", MutexName = @"Local\MAJ-3-Clics", ShowEvent = @"Local\MAJ-3-Clics-Show", QuitEvent = @"Local\MAJ-3-Clics-Quit";
        const string LogonTask = "MAJ 3 Clics", OpenTask = "MAJ 3 Clics - Ouvrir";
        const string UninstallKey = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\MAJ-3-Clics";

        public static string Folder => Path.Combine(Environment.GetEnvironmentVariable("ProgramW6432") ?? Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), Name);
        static string Exe => Path.Combine(Folder, "MAJ-3-Clics.exe");
        static string Current => typeof(Setup).Assembly.Location;
        static string Sys(string exe) => Path.Combine(Environment.SystemDirectory, exe);
        static string[] Shortcuts => new[] { Environment.SpecialFolder.DesktopDirectory, Environment.SpecialFolder.Programs }
            .Select(f => Path.Combine(Environment.GetFolderPath(f), Name + ".lnk")).ToArray();
        /// <summary>Dossier de la version 1, dans le profil de l'utilisateur.</summary>
        static string OldFolder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "MAJ-3-Clics");

        public static bool IsInstalledCopy => string.Equals(Path.GetFullPath(Current), Exe, StringComparison.OrdinalIgnoreCase);

        static bool IsAdmin
        {
            get { using (var id = WindowsIdentity.GetCurrent()) return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator); }
        }

        /// <summary>Relance cette commande en administrateur. Faux si l'utilisateur a dit non.</summary>
        static bool Elevate(string args, out int code)
        {
            code = 1;
            try
            {
                using (var p = Process.Start(new ProcessStartInfo(Current, args) { UseShellExecute = true, Verb = "runas" })) { p.WaitForExit(); code = p.ExitCode; }
                return true;
            }
            catch (Win32Exception ex) when (ex.NativeErrorCode == 1223) { Log.Write("Autorisation refusée."); return false; }
        }

        public static int OpenInstalled()
        {
            if (Runner.Run(Sys("schtasks.exe"), "/run /tn \"" + OpenTask + "\"", 1).ExitCode == 0) return 0;
            Elevate("--show", out int code);
            return code;
        }

        /// <summary>Ouvre la copie installée ; sans fenêtre si quiet.</summary>
        static int Start(bool quiet) => Runner.Run(Sys("schtasks.exe"), "/run /tn \"" + (quiet ? LogonTask : OpenTask) + "\"", 1).ExitCode;

        /// <param name="start">Faux quand le programme qui a demandé l'autorisation ouvrira l'appli lui-même.</param>
        public static int Install(bool quiet, bool start)
        {
            if (!IsAdmin)
            {
                if (!Elevate("--install --no-start" + (quiet ? " --quiet" : ""), out int code)) return 2;
                return code == 0 ? Start(quiet) : code;
            }

            StopRunning();
            Directory.CreateDirectory(Folder);
            if (!IsInstalledCopy) Retry(() => File.Copy(Current, Exe, true));
            CreateTask(LogonTask, "--tray", true);
            CreateTask(OpenTask, "--show", false);
            foreach (var link in Shortcuts) CreateShortcut(link);
            using (var k = Registry.LocalMachine.CreateSubKey(UninstallKey))
            {
                k.SetValue("DisplayName", Name);
                k.SetValue("DisplayVersion", typeof(Setup).Assembly.GetName().Version.ToString(3));
                k.SetValue("Publisher", "BinaryRulez");
                k.SetValue("DisplayIcon", Exe + ",0");
                k.SetValue("InstallLocation", Folder);
                k.SetValue("UninstallString", "\"" + Exe + "\" --uninstall");
                k.SetValue("NoModify", 1); k.SetValue("NoRepair", 1);
            }
            RemoveOldVersions();
            Log.Write("Installé dans " + Folder);
            return start ? Start(quiet) : 0;
        }

        /// <summary>Versions 1 et 2, installées dans le profil. Leurs scores importés étaient une copie : QuickBenchmark garde les siens.</summary>
        static void RemoveOldVersions()
        {
            using (var run = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true)) run?.DeleteValue("MAJ-3-Clics", false);
            Registry.CurrentUser.DeleteSubKeyTree(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\MAJ-3-Clics", false);
            RemoveFolder(OldFolder);
            RemoveFolder(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MAJ-3-Clics"));
        }

        public static int Uninstall(bool quiet)
        {
            if (!quiet && MessageBox.Show("Désinstaller MAJ 3 Clics ?", Name, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return 0;
            if (!IsAdmin) { Elevate("--uninstall --quiet", out int code); return code; }
            StopRunning();
            foreach (var t in new[] { LogonTask, OpenTask }) Runner.Run(Sys("schtasks.exe"), "/delete /f /tn \"" + t + "\"", 1);
            foreach (var link in Shortcuts) if (File.Exists(link)) File.Delete(link);
            Registry.LocalMachine.DeleteSubKeyTree(UninstallKey, false);
            Registry.CurrentUser.DeleteSubKeyTree(Updater.SettingsKey, false);
            // Un programme ouvert ne peut pas s'effacer, mais il peut se déplacer.
            if (IsInstalledCopy) File.Move(Exe, Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Temp", "MAJ-3-Clics-" + Guid.NewGuid().ToString("N") + ".tmp"));
            RemoveFolder(Folder);
            return 0;
        }

        static void StopRunning()
        {
            if (EventWaitHandle.TryOpenExisting(QuitEvent, out var ev)) using (ev) ev.Set();
            int self = Process.GetCurrentProcess().Id;
            Func<bool> running = () =>
            {
                var all = Process.GetProcessesByName("MAJ-3-Clics");
                try { return all.Any(p => p.Id != self && Same(p)); }
                finally { foreach (var p in all) p.Dispose(); }
            };
            if (!SpinWaitSlow(() => !running(), 15000)) throw new InvalidOperationException("MAJ 3 Clics est ouvert et travaille. Ferme-le, puis recommence.");
        }

        /// <summary>Vrai pour la copie installée. Le petit programme qui a demandé l'autorisation, lui, attend sa fin.</summary>
        static bool Same(Process p)
        {
            try { var f = p.MainModule.FileName; return string.Equals(f, Exe, StringComparison.OrdinalIgnoreCase) || f.StartsWith(OldFolder, StringComparison.OrdinalIgnoreCase); }
            catch (Win32Exception) { return false; }
            catch (InvalidOperationException) { return false; }
        }

        static bool SpinWaitSlow(Func<bool> done, int ms)
        {
            for (int t = 0; t < ms; t += 250) { if (done()) return true; Thread.Sleep(250); }
            return done();
        }

        static void CreateTask(string name, string args, bool atLogon)
        {
            string sid;
            using (var id = WindowsIdentity.GetCurrent()) sid = id.User.Value;
            var file = Path.Combine(Folder, "tache.xml");
            File.WriteAllText(file, TaskXml(Exe, args, sid, atLogon), Encoding.Unicode);
            try
            {
                var r = Runner.Run(Sys("schtasks.exe"), "/create /f /tn \"" + name + "\" /xml \"" + file + "\"", 1);
                if (r.ExitCode != 0) throw new InvalidOperationException("Tâche « " + name + " » refusée : " + r.Output.Trim());
            }
            finally { File.Delete(file); }
        }

        public static string TaskXml(string exe, string args, string sid, bool atLogon) =>
            "<?xml version=\"1.0\" encoding=\"UTF-16\"?>\r\n<Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">" +
            "<RegistrationInfo><Description>MAJ 3 Clics : mises à jour du PC</Description></RegistrationInfo>" +
            "<Triggers>" + (atLogon ? "<LogonTrigger><Enabled>true</Enabled><UserId>" + sid + "</UserId><Delay>PT15S</Delay></LogonTrigger>" : "") + "</Triggers>" +
            "<Principals><Principal id=\"Author\"><UserId>" + sid + "</UserId><LogonType>InteractiveToken</LogonType><RunLevel>HighestAvailable</RunLevel></Principal></Principals>" +
            "<Settings><MultipleInstancesPolicy>Parallel</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>" +
            "<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><ExecutionTimeLimit>PT0S</ExecutionTimeLimit><Priority>5</Priority></Settings>" +
            "<Actions Context=\"Author\"><Exec><Command>" + SecurityElement.Escape(exe) + "</Command><Arguments>" + args + "</Arguments></Exec></Actions></Task>";

        static void CreateShortcut(string link)
        {
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true));
            dynamic s = shell.CreateShortcut(link);
            s.TargetPath = Exe; s.WorkingDirectory = Folder; s.IconLocation = Exe + ",0"; s.Description = "Mettre à jour Windows, les pilotes et les applis";
            s.Save();
        }

        static void Retry(Action a)
        {
            for (int i = 1; ; i++)
                try { a(); return; }
                catch (IOException) when (i < 20) { Thread.Sleep(250); }
        }

        static void RemoveFolder(string dir)
        {
            try { if (Directory.Exists(dir)) Retry(() => Directory.Delete(dir, true)); }
            catch (Exception ex) { Log.Write("Dossier non supprimé, " + dir + " : " + ex.Message); }
        }
    }
}
