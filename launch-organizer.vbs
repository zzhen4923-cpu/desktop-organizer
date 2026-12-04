Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
ps1 = fso.BuildPath(scriptDir, "organize-desktop.ps1")

extraArgs = ""
For Each arg In WScript.Arguments
    extraArgs = extraArgs & " " & Chr(34) & arg & Chr(34)
Next

cmd = "powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File " & Chr(34) & ps1 & Chr(34) & extraArgs
sh.Run cmd, 0, False
