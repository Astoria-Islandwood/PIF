"""usage: make_job.py OUTPUT.ps1

Writes one PowerShell 3.0 script for the reference VM. It contains the probe and creates the test files in a new
directory below %TEMP%, reads their native length, allocation and times before and after, and removes the directory.
"""
import base64
import pathlib
import sys

here = pathlib.Path(__file__).parent
s="$ErrorActionPreference='Stop'\n$d=Join-Path $env:TEMP ('pif-stat2-'+[Guid]::NewGuid().ToString('N'))\n$null=New-Item -ItemType Directory \"$d\\t\\sub\"\ntry {\n"
for n in ('stat2.c','run.sh'):
    s+=f"[IO.File]::WriteAllBytes(\"$d\\{n}\",[Convert]::FromBase64String('{base64.b64encode((here/n).read_bytes().replace(b'\r\n',b'\n')).decode()}'))\n"
s+=r'''
Add-Type @"
using System;using System.IO;using Microsoft.Win32.SafeHandles;using System.Runtime.InteropServices;
public static class N{
 [StructLayout(LayoutKind.Sequential)]public struct B{public long c,a,w,h;public uint attr,pad;}
 [StructLayout(LayoutKind.Sequential)]public struct S{public long alloc,eof;public uint links;public byte del,dir;public short pad;}
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool DeviceIoControl(SafeFileHandle h,uint c,IntPtr i,uint n,IntPtr o,uint m,out uint r,IntPtr v);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool SetFileInformationByHandle(SafeFileHandle h,int k,ref B b,int n);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool GetFileInformationByHandleEx(SafeFileHandle h,int k,out B b,int n);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool GetFileInformationByHandleEx(SafeFileHandle h,int k,out S b,int n);
 const long E=116444736000000000;
 static void Ok(bool b){if(!b)throw new System.ComponentModel.Win32Exception();}
 public static void Size(string p,long n,bool sparse){using(var f=File.Create(p)){uint r;if(sparse)Ok(DeviceIoControl(f.SafeFileHandle,0x900C4,IntPtr.Zero,0,IntPtr.Zero,0,out r,IntPtr.Zero));f.SetLength(n);}}
 public static void Times(string p,long a,long m,long c){using(var f=File.Open(p,FileMode.Open,FileAccess.ReadWrite)){var b=new B();b.a=E+a*10000000;b.w=E+m*10000000;b.h=E+c*10000000;Ok(SetFileInformationByHandle(f.SafeFileHandle,0,ref b,40));}}
 static long Q(long t){long v=t-E;return v>=0||v%10000000==0?v/10000000:v/10000000-1;}
 public static string Get(string p){using(var f=File.Open(p,FileMode.Open,FileAccess.Read)){B b;S s;Ok(GetFileInformationByHandleEx(f.SafeFileHandle,0,out b,40));Ok(GetFileInformationByHandleEx(f.SafeFileHandle,1,out s,24));return string.Format("length {0} allocated {1} atime {2} mtime {3} ctime {4} sparse {5}",s.eof,s.alloc,Q(b.a),Q(b.w),Q(b.h),(b.attr&0x200)!=0?1:0);}}
}
"@
$t="$d\t"; $a=[Text.Encoding]::ASCII
[IO.File]::WriteAllBytes("$t\f21",$a.GetBytes('twenty-one characters')); [IO.File]::WriteAllBytes("$t\f300",$a.GetBytes('x'*300))
foreach($n in 0,1,511,512,513,2097151){ [IO.File]::WriteAllBytes("$t\zdata_$n",(New-Object byte[] $n)) }
$g=4294967296
foreach($n in ($g-513),($g-512),($g-511),($g-510),($g-1),$g,($g+1),($g+2),(2*$g-512),(2*$g-511),1099511627776){ [N]::Size("$t\zsparse_$n",$n,$true) }
$free=(New-Object IO.DriveInfo $d.Substring(0,1)).AvailableFreeSpace; "free GiB: $([int]($free/1GB))"
if($free -gt 20GB){ foreach($n in ($g-512),($g-511)){ [N]::Size("$t\zfull_$n",$n,$false) } } else { "SKIPPED zfull: too little space" }
$v=-4294967295,-1,0,1,2147483647,2147483648,4294967295,4294967296,4294967297
for($i=0;$i -lt $v.Count;$i++){ $x=$v[$i];$y=$v[($i+1)%$v.Count];$z=$v[($i+2)%$v.Count]; $p="$t\ztime_${x}_${y}_${z}"; [IO.File]::WriteAllBytes($p,$a.GetBytes('t')); [N]::Times($p,$x,$y,$z) }
function Read-Native($when){ Get-ChildItem $t -Filter 'z*' | Sort-Object Name | % { "NATIVE $when $($_.Name) $([N]::Get($_.FullName))" } }
Read-Native before
$u='/dev/fs/'+$d.Substring(0,1).ToUpper()+$d.Substring(2).Replace('\','/')
$w=[Diagnostics.Stopwatch]::StartNew()
Start-Process "$env:SystemRoot\psxrun.exe" "-u /bin/ksh `"$u/run.sh`" `"$u/work`" `"$u/t`""
$r="$d\work\result.txt"; $text=''
while ($w.Elapsed.TotalSeconds -lt 100) { Start-Sleep -Milliseconds 500
  if (Test-Path $r) { $f=New-Object IO.FileStream($r,'Open','Read','ReadWrite,Delete'); $sr=New-Object IO.StreamReader($f); $text=$sr.ReadToEnd(); $sr.Close(); if ($text -match '(?m)^all-finished') { break } } }
"seconds=$([int]$w.Elapsed.TotalSeconds)"; $text.Replace($d,'WORK').Replace($u,'WORK')
Read-Native after
} finally { Start-Sleep -Milliseconds 700; Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue; "removed=$(-not (Test-Path $d))" }
'''
pathlib.Path(sys.argv[1]).write_text(s,encoding='utf-8')
