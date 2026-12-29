# Looks at the processes of "forkstate hold" from outside SUA. Read-only: it lists processes, handles, memory regions and
# object names, and duplicates handles only to ask for their type, name and size. Needs an administrator's 64-bit PowerShell.
Add-Type @"
using System;using System.Collections.Generic;using System.Diagnostics;using System.Runtime.InteropServices;
public class H{public ulong Object,Pid,Value;public uint Access,Attributes;public ushort Type;}
public static class Native{
 [StructLayout(LayoutKind.Sequential)]struct U{public ushort l,m;public IntPtr b;}
 [StructLayout(LayoutKind.Sequential)]struct O{public int len;public IntPtr root,name;public uint attr;public IntPtr sd,qos;}
 [StructLayout(LayoutKind.Sequential)]struct M{public IntPtr b,ab;public uint ap,pad;public IntPtr size;public uint state,protect,type,pad2;}
 [DllImport("ntdll.dll")]static extern int NtQuerySystemInformation(int c,IntPtr b,int n,out int r);
 [DllImport("ntdll.dll")]static extern int NtQueryObject(IntPtr h,int c,IntPtr b,int n,out int r);
 [DllImport("ntdll.dll")]static extern int NtOpenDirectoryObject(out IntPtr h,uint a,ref O o);
 [DllImport("ntdll.dll")]static extern int NtQueryDirectoryObject(IntPtr h,IntPtr b,int n,bool one,bool restart,ref uint c,out int r);
 [DllImport("kernel32.dll",SetLastError=true)]static extern IntPtr OpenProcess(uint a,bool i,int p);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool DuplicateHandle(IntPtr s,IntPtr h,IntPtr t,out IntPtr o,uint a,bool i,uint f);
 [DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")]static extern IntPtr VirtualQueryEx(IntPtr h,IntPtr a,out M m,IntPtr n);
 public static List<H> Handles(){int n=1<<20,r;IntPtr b;for(;;){b=Marshal.AllocHGlobal(n);int s=NtQuerySystemInformation(64,b,n,out r);if(s==0)break;Marshal.FreeHGlobal(b);if(s!=unchecked((int)0xC0000004))throw new Exception("handles "+s.ToString("X"));n*=2;}
  var l=new List<H>();long c=Marshal.ReadInt64(b);for(long i=0;i<c;i++){IntPtr p=new IntPtr(b.ToInt64()+16+40*i);l.Add(new H{Object=(ulong)Marshal.ReadInt64(p),Pid=(ulong)Marshal.ReadInt64(p,8),Value=(ulong)Marshal.ReadInt64(p,16),Access=(uint)Marshal.ReadInt32(p,24),Type=(ushort)Marshal.ReadInt16(p,30),Attributes=(uint)Marshal.ReadInt32(p,32)});}Marshal.FreeHGlobal(b);return l;}
 static string Text(IntPtr h,int c){IntPtr b=Marshal.AllocHGlobal(4096);int r;string t="";if(NtQueryObject(h,c,b,4096,out r)==0){var u=(U)Marshal.PtrToStructure(b,typeof(U));if(u.l>0)t=Marshal.PtrToStringUni(u.b,u.l/2);}Marshal.FreeHGlobal(b);return t;}
 public static string Describe(int pid,ulong value,bool name){IntPtr p=OpenProcess(0x40,false,pid),h;if(p==IntPtr.Zero)return "?";string t="?";if(DuplicateHandle(p,(IntPtr)(long)value,(IntPtr)(-1),out h,0,false,2)){t=name?Text(h,1):Text(h,2);CloseHandle(h);}CloseHandle(p);return t;}
 [DllImport("ntdll.dll")]static extern int NtQuerySection(IntPtr h,int c,out B b,IntPtr n,IntPtr r);
 [StructLayout(LayoutKind.Sequential)]struct B{public IntPtr b;public uint attr;public long size;}
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern IntPtr GetModuleHandle(string n);
 [DllImport("kernel32.dll",CharSet=CharSet.Ansi)]static extern IntPtr GetProcAddress(IntPtr m,string n);
 public static bool HasNative(string n){return GetProcAddress(GetModuleHandle("ntdll.dll"),n)!=IntPtr.Zero;}
 public static long SectionSize(int pid,ulong value){IntPtr p=OpenProcess(0x40,false,pid),h;B b=new B();b.size=-1;if(p==IntPtr.Zero)return -1;if(DuplicateHandle(p,(IntPtr)(long)value,(IntPtr)(-1),out h,0,false,2)){if(NtQuerySection(h,0,out b,(IntPtr)Marshal.SizeOf(typeof(B)),IntPtr.Zero)!=0)b.size=-1;CloseHandle(h);}CloseHandle(p);return b.size;}
 public static string Directory(string path){var u=new U();u.b=Marshal.StringToHGlobalUni(path);u.l=u.m=(ushort)(2*path.Length);IntPtr p=Marshal.AllocHGlobal(16);Marshal.StructureToPtr(u,p,false);var o=new O();o.len=Marshal.SizeOf(typeof(O));o.name=p;o.attr=0x40;IntPtr h;int s=NtOpenDirectoryObject(out h,1,ref o);if(s!=0)return "error "+s.ToString("X8");
  var l=new List<string>();uint c=0;int r;IntPtr b=Marshal.AllocHGlobal(4096);while(NtQueryDirectoryObject(h,b,4096,true,false,ref c,out r)==0){var n=(U)Marshal.PtrToStructure(b,typeof(U));var t=(U)Marshal.PtrToStructure(new IntPtr(b.ToInt64()+16),typeof(U));l.Add(Marshal.PtrToStringUni(n.b,n.l/2)+"="+Marshal.PtrToStringUni(t.b,t.l/2));}CloseHandle(h);l.Sort();return string.Join(", ",l.ToArray());}
 public static int Mapped(int pid,long size){IntPtr p=OpenProcess(0x400,false,pid);int k=0;long a=0;M m;while(VirtualQueryEx(p,(IntPtr)a,out m,(IntPtr)Marshal.SizeOf(typeof(M)))!=IntPtr.Zero){if(m.type==0x40000&&m.state==0x1000&&m.b==m.ab&&m.size.ToInt64()==size)k++;a=m.b.ToInt64()+m.size.ToInt64();if(a<=0||a>=0x7ffffff0000)break;}CloseHandle(p);return k;}
}
"@

function Get-Server { $p=@(Get-Process psxss); if ($p.Count -ne 1) { throw "$($p.Count) server processes" }; $p[0].Id }

# One system-wide snapshot: the threads of this server process, 0 if it is gone, and how many of the given processes have a
# thread that waits for the reply to an LPC request. Such a process has a call at the server that is not finished.
function Get-Sample($server, $ids) {
  $all=[Diagnostics.Process]::GetProcesses(); $waiting=0
  foreach ($p in $all) {
    if ($ids -contains $p.Id) { if (@($p.Threads | ? { "$($_.ThreadState)" -eq 'Wait' -and "$($_.WaitReason)" -eq 'LpcReply' }).Count) { $waiting++ } }
  }
  New-Object PSObject -Property @{ Threads=@($all | ? { $_.Id -eq $server -and $_.ProcessName -eq 'psxss' } | % { $_.Threads } | ? { $_ }).Count; Waiting=$waiting }
}

function Get-Range($numbers) { $m=$numbers | Measure-Object -Minimum -Maximum; "$($m.Minimum)-$($m.Maximum)" }

# All distinct values with the number of processes that have them. One wrong process changes the line.
function Get-Summary($values) { ($values | Group-Object | Sort-Object Name | % { "$($_.Name) in $($_.Count)" }) -join ', ' }

# Looks at every process of one program file. Returns the observations for expected-outside.txt, and the thread samples.
function Watch-Hold($name, $server) {
  $all=@(Get-WmiObject Win32_Process | ? { $_.ExecutablePath -and (Split-Path $_.ExecutablePath -Leaf) -eq $name })
  $ids=@($all | % { [int]$_.ProcessId })
  $root=@($all | ? { $ids -notcontains [int]$_.ParentProcessId })
  if ($root.Count -ne 1) { throw "$name has $($root.Count) first processes" }
  $r=[int]$root[0].ProcessId; $others=@($ids | ? { $_ -ne $r })

  $until=[DateTime]::Now.AddSeconds(5)
  while ((Get-Sample $server $others).Waiting -lt $others.Count -and [DateTime]::Now -lt $until) { Start-Sleep -Milliseconds 100 }
  $samples=@(1..10 | % { Get-Sample $server $others; Start-Sleep -Milliseconds 200 })

  $of=@{}; foreach ($i in $ids+$server) { $of[$i]=@{} }
  $handles=@{}; foreach ($i in $ids) { $handles[$i]=@() }
  foreach ($x in [Native]::Handles()) { $i=[int]$x.Pid; if ($of.ContainsKey($i)) { $of[$i][$x.Object]=1; if ($i -ne $server) { $handles[$i]+=$x } } }
  $types=@{}; $names=@{}; $see=@{}
  foreach ($i in $ids) {
    $v=@{ports=0; sections=@(); size=@(); inherited=0; files=@(); driver=@(); markers=@()}
    foreach ($x in $handles[$i]) {
      if (-not $types[$x.Type]) { $t=[Native]::Describe($i,$x.Value,$false); if ($t -ne '?') { $types[$x.Type]=$t } }
      $shared=$of[$server].ContainsKey($x.Object)
      switch ($types[$x.Type]) {
        'ALPC Port' { $v.ports++ }
        'Section' { if ($shared) { $v.sections+=$x.Object; $v.size+=[Native]::SectionSize($i,$x.Value); if ($i -ne $r -and $of[$r].ContainsKey($x.Object)) { $v.inherited++ } } }
        'File' { if ($shared) {
            if (-not $names.ContainsKey($x.Object)) { $names[$x.Object]=[Native]::Describe($i,$x.Value,$true) }
            if ($names[$x.Object] -match '\\t_keeps_(open|dupfd)_\d\d$') { $v.markers+=$matches[0] } }
          if ($shared -and $of[$r].ContainsKey($x.Object)) {
            if ($names[$x.Object] -like '*\t_hold') { $v.files+=$x.Object }
            if ($names[$x.Object] -eq '\Device\PsxDrv') { $v.driver+=$x } } }
      }
    }
    $see[$i]=$v
  }
  # Driver handles for the test file are those whose object the children hold too.
  $test=@{}; foreach ($i in $others) { foreach ($x in $see[$i].driver) { $test[$x.Object]=1 } }
  $access=@{}; foreach ($i in $ids) { $access[$i]=(@($see[$i].driver | ? { $test[$_.Object] } | % { $_.Access.ToString('x') }) | Sort-Object) -join '+' }
  # What each child says about itself, next to what its handles show.
  $kept=@($others | % { "$(@($see[$_].markers | % { $_.Split('_')[2] }) -join '+'):$($access[$_])" })
  $numbers=@($others | % { $see[$_].markers } | % { [int]$_.Split('_')[3] } | Sort-Object) -join ' '
  $sections=@($ids | % { $see[$_].sections } | Sort-Object -Unique)
  $objects=@($ids | % { $see[$_].files } | Sort-Object -Unique)
  $lines=@(
    "processes $($ids.Count)"
    "children-of-the-first-process $(@($all | ? { [int]$_.ParentProcessId -eq $r }).Count)"
    "threads $(Get-Summary ($all | % { $_.ThreadCount }))"
    "port-handles $(Get-Summary ($ids | % { $see[$_].ports }))"
    "sections-also-in-server $(Get-Summary ($ids | % { $see[$_].sections.Count }))"
    "section-objects-behind-them $($sections.Count)"
    "size-of-these-sections $(Get-Summary ($ids | % { $see[$_].size -join '+' }))"
    "mapped-regions-of-that-size $(Get-Summary ($ids | % { [Native]::Mapped($_,0x20000) }))"
    "children-with-a-section-of-the-parent $(@($others | ? { $see[$_].inherited }).Count)"
    "file-handles-of-the-first-process $($see[$r].files.Count)"
    "file-handles-of-children $(Get-Summary ($others | % { $see[$_].files.Count }))"
    "file-objects-behind-them $($objects.Count)"
    "driver-access-of-the-first-process $($access[$r])"
    "child-numbers $(if ($numbers -eq (0..39 -join ' ')) { '0 to 39, each once' } else { $numbers })"
    "driver-access-of-children-by-kept-descriptor $(Get-Summary $kept)"
    "driver-access-of-the-first-process-for-other-files $(@($see[$r].driver | ? { -not $test[$_.Object] } | % { $_.Access.ToString('x') }) -join '+')"
    "children-waiting-for-a-reply-in-each-sample $(($samples | % { $_.Waiting } | Sort-Object -Unique) -join ',')"
  )
  New-Object PSObject -Property @{ Lines=$lines; Samples=$samples; Children=$others.Count }
}

# Ten samples, each with the server present and fewer threads than there are blocked calls. Returns the problems.
function Test-Samples($samples) {
  $n=@($samples); if ($n.Count -ne 10) { "$($n.Count) samples in place of 10" }
  for ($i=0; $i -lt $n.Count; $i++) { if (-not ($n[$i].Threads -ge 1 -and $n[$i].Threads -le 39)) { "sample $($i+1): the server has $($n[$i].Threads) threads" } }
}

# Compares one view with the expected lines. Returns the reasons why it is not acceptable, or nothing.
function Test-View($view, $expected) {
  if (($view.Lines -join "`n") -cne ($expected -join "`n")) { 'the outside view differs' }
  Test-Samples $view.Samples
  $i=0; foreach ($s in $view.Samples) { $i++; if ($s.Waiting -ne 40) { "sample ${i}: $($s.Waiting) children wait" } }
}

# The named ports that programs, session managers, debuggers and the Session Manager use.
function Test-Ports($found) {
  $have=$found -split ', '
  foreach ($n in 'ApiPort','DBGMSGPORT','RUNPORT','SbApiPort','TTYPORT') { if ($have -cnotcontains "$n=ALPC Port") { "port $n is missing or has another type: $found" } }
}
