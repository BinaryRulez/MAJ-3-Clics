using System;
using System.Runtime.InteropServices;

namespace Maj3Clics
{
    static class Native
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct FileInfo { public uint Size; public string Path; public IntPtr Handle; public IntPtr Subject; }

        [StructLayout(LayoutKind.Sequential)]
        struct TrustData
        {
            public uint Size; public IntPtr Policy; public IntPtr Sip;
            public uint UiChoice, Revocation, UnionChoice;
            public IntPtr File;
            public uint StateAction; public IntPtr StateData; public IntPtr Url;
            public uint ProviderFlags, UiContext; public IntPtr SignatureSettings;
        }

        [DllImport("wintrust.dll", CharSet = CharSet.Unicode)]
        static extern uint WinVerifyTrust(IntPtr hwnd, ref Guid action, ref TrustData data);

        [DllImport("kernel32.dll")]
        static extern uint SetThreadExecutionState(uint flags);

        /// <summary>0 = signature valide et de confiance.</summary>
        public static uint VerifySignature(string path)
        {
            var fi = new FileInfo { Size = (uint)Marshal.SizeOf(typeof(FileInfo)), Path = path };
            IntPtr p = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(FileInfo)));
            Marshal.StructureToPtr(fi, p, false);
            try
            {
                var action = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
                var d = new TrustData
                {
                    Size = (uint)Marshal.SizeOf(typeof(TrustData)),
                    UiChoice = 2, // aucune fenêtre
                    UnionChoice = 1, // fichier
                    File = p,
                    StateAction = 1 // vérifier
                };
                uint result = WinVerifyTrust(new IntPtr(-1), ref action, ref d);
                d.StateAction = 2; // libérer
                WinVerifyTrust(new IntPtr(-1), ref action, ref d);
                return result;
            }
            finally { Marshal.DestroyStructure(p, typeof(FileInfo)); Marshal.FreeHGlobal(p); }
        }

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr window, string app, string ids);

        public static void DarkScrollBar(IntPtr control) => SetWindowTheme(control, "DarkMode_Explorer", null);

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        struct Privilege { public uint Count; public long Luid; public uint Attributes; }
        [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool LookupPrivilegeValue(string system, string name, out long luid);
        [DllImport("advapi32.dll", SetLastError = true)] static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref Privilege state, int length, IntPtr previous, IntPtr needed);
        [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

        /// <summary>Active un droit que le compte possède déjà, comme changer le propriétaire d'un fichier.</summary>
        public static void EnablePrivilege(string name)
        {
            if (!OpenProcessToken(GetCurrentProcess(), 0x28, out var token)) throw new System.ComponentModel.Win32Exception();
            try
            {
                var p = new Privilege { Count = 1, Attributes = 2 };
                if (!LookupPrivilegeValue(null, name, out p.Luid) || !AdjustTokenPrivileges(token, false, ref p, 0, IntPtr.Zero, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception();
            }
            finally { CloseHandle(token); }
        }

        /// <summary>Empêche la mise en veille tant que le fil appelant vit.</summary>
        public static void KeepAwake(bool on)
        {
            try { SetThreadExecutionState(on ? 0x80000001u : 0x80000000u); }
            catch (DllNotFoundException) { }
            catch (EntryPointNotFoundException) { }
        }
    }
}
