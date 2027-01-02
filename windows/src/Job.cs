using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Maj3Clics
{
    /// <summary>Suit un programme et tous ceux qu'il lance, même après sa propre fin. N'arrête jamais rien.</summary>
    public sealed class Job : IDisposable
    {
        readonly IntPtr _handle = CreateJobObject(IntPtr.Zero, null);

        /// <summary>À appeler juste après le lancement : seuls les programmes lancés ensuite sont suivis.</summary>
        public void Add(IntPtr process)
        {
            if (!AssignProcessToJobObject(_handle, process)) Log.Write("Suivi du programme impossible : " + new Win32Exception(Marshal.GetLastWin32Error()).Message);
        }

        /// <summary>Nombre de programmes suivis encore en marche.</summary>
        public int Running => QueryInformationJobObject(_handle, 1, out Accounting a, Marshal.SizeOf(typeof(Accounting)), IntPtr.Zero) ? a.Active : 0;

        public void Dispose() => CloseHandle(_handle);

        [StructLayout(LayoutKind.Sequential)]
        struct Accounting { public long User, Kernel, PeriodUser, PeriodKernel; public int Faults, Total, Active, Terminated; }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")] static extern bool QueryInformationJobObject(IntPtr job, int kind, out Accounting info, int size, IntPtr needed);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    }
}
