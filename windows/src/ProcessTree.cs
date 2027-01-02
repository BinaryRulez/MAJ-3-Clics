using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace Maj3Clics
{
    /// <summary>Suit un programme et tous ceux qu'il lance, même après sa propre fin. N'arrête jamais rien.
    /// Les regroupements de Windows (job) ne suffisent pas : ce que winget lance en sort.</summary>
    public sealed class ProcessTree : IDisposable
    {
        readonly HashSet<int> _known = new HashSet<int>(), _alive = new HashSet<int>(), _before = new HashSet<int>();
        volatile bool _stop;

        public ProcessTree()
        {
            foreach (var p in Snapshot()) _before.Add(p.Id);
            var copy = Log.Copy;
            new Thread(() =>
            {
                Log.Copy = copy;
                // Vite au début : un programme intermédiaire peut ne vivre qu'un instant.
                for (int n = 0; !_stop; n++) { Look(); Thread.Sleep(n < 600 ? 50 : 300); }
            }) { IsBackground = true }.Start();
        }

        public void Add(int pid) { lock (_known) { _known.Add(pid); _alive.Add(pid); } }

        /// <summary>Nombre de programmes suivis encore en marche.</summary>
        public int Running { get { Look(); lock (_known) return _alive.Count; } }

        void Look()
        {
            lock (_known)
            {
                var all = Snapshot();
                if (all.Count == 0) return; // Windows n'a pas répondu
                bool more = true;
                while (more)
                {
                    more = false;
                    foreach (var p in all)
                        if (_known.Contains(p.Parent) && !_before.Contains(p.Id) && _known.Add(p.Id)) { more = true; Log.Write("Suivi : " + p.Name + " (" + p.Id + ")"); }
                }
                _alive.Clear();
                foreach (var p in all) if (_known.Contains(p.Id)) _alive.Add(p.Id);
            }
        }

        public void Dispose() => _stop = true;

        static List<Entry32> Snapshot()
        {
            var list = new List<Entry32>();
            var h = CreateToolhelp32Snapshot(2, 0);
            if (h == new IntPtr(-1)) return list;
            try
            {
                var e = new Entry32 { Size = Marshal.SizeOf(typeof(Entry32)) };
                for (bool ok = Process32FirstW(h, ref e); ok; ok = Process32NextW(h, ref e)) list.Add(e);
            }
            finally { CloseHandle(h); }
            return list;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct Entry32
        {
            public int Size, Usage, Id; public IntPtr Heap; public int Module, Threads, Parent, Priority, Flags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        }
        [DllImport("kernel32.dll")] static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint pid);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32FirstW(IntPtr h, ref Entry32 e);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32NextW(IntPtr h, ref Entry32 e);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    }
}
