using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Maj3Clics
{
    /// <summary>Lance un programme avec les droits ordinaires de la session, comme un double-clic dans l'Explorateur.
    /// winget refuse de désinstaller en administrateur une application installée pour un seul utilisateur.</summary>
    public static class AsUser
    {
        /// <summary>Attend la fin et rend le code de sortie. La commande passe par cmd : elle ne doit contenir que du texte sûr.</summary>
        public static int Run(string command, int timeoutMinutes, ProcessTree tree = null)
        {
            Log.Write("Commande, sans droits administrateur : " + command);
            IntPtr process = IntPtr.Zero, token = IntPtr.Zero, copy = IntPtr.Zero;
            var info = new ProcessInfo();
            try
            {
                GetWindowThreadProcessId(GetShellWindow(), out uint pid);
                if (pid == 0) throw new InvalidOperationException("Explorateur Windows introuvable.");
                process = OpenProcess(0x1000, false, pid); // PROCESS_QUERY_LIMITED_INFORMATION
                Check(process != IntPtr.Zero);
                Check(OpenProcessToken(process, 0x2, out token)); // TOKEN_DUPLICATE
                Check(DuplicateTokenEx(token, 0x18B, IntPtr.Zero, 2, 1, out copy)); // jeton principal
                var start = new StartupInfo { Size = Marshal.SizeOf(typeof(StartupInfo)), Desktop = @"winsta0\default" };
                var line = new System.Text.StringBuilder("cmd.exe /d /s /c \"" + command + "\"", 2048);
                Check(CreateProcessWithTokenW(copy, 1, System.IO.Path.Combine(Environment.SystemDirectory, "cmd.exe"), line,
                    0x08000000, IntPtr.Zero, Environment.SystemDirectory, ref start, out info)); // CREATE_NO_WINDOW
                tree?.Add(info.ProcessId);
                if (WaitForSingleObject(info.Process, (uint)timeoutMinutes * 60000) != 0)
                    throw new TimeoutException("Toujours en cours après " + timeoutMinutes + " minutes.");
                Check(GetExitCodeProcess(info.Process, out int code));
                Log.Write("Code de sortie : 0x" + code.ToString("X8"));
                return code;
            }
            finally { foreach (var h in new[] { info.Thread, info.Process, copy, token, process }) if (h != IntPtr.Zero) CloseHandle(h); }
        }

        static void Check(bool ok) { if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error()); }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct StartupInfo
        {
            public int Size; public string Reserved, Desktop, Title;
            public int X, Y, XSize, YSize, XChars, YChars, Fill, Flags; public short Show, Reserved2;
            public IntPtr Reserved3, Input, Output, Error;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct ProcessInfo { public IntPtr Process, Thread; public int ProcessId, ThreadId; }

        [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
        [DllImport("advapi32.dll", SetLastError = true)] static extern bool DuplicateTokenEx(IntPtr token, uint access, IntPtr attributes, int level, int type, out IntPtr copy);
        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool CreateProcessWithTokenW(IntPtr token, uint logon, string exe, System.Text.StringBuilder line, uint flags, IntPtr environment, string folder, ref StartupInfo start, out ProcessInfo info);
        [DllImport("kernel32.dll", SetLastError = true)] static extern uint WaitForSingleObject(IntPtr h, uint ms);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetExitCodeProcess(IntPtr h, out int code);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    }
}
