' DartsTipp: ütemezett import ablak nélkül (a Feladatütemező ezt hívja 5 percenként a verseny idején).
' A ma zajló aktív versenyeket tölti le a PDC-ből és küldi a Supabase-be; a kimenet: tools\logs\import-ÉÉÉÉ-HH.log
' Kézi, látható futtatás: import.cmd
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
root = fso.GetParentFolderName(fso.GetParentFolderName(WScript.ScriptFullName))
sh.CurrentDirectory = root
If Not fso.FolderExists(root & "\tools\logs") Then fso.CreateFolder(root & "\tools\logs")
logf = "tools\logs\import-" & Year(Now) & "-" & Right("0" & Month(Now), 2) & ".log"
sh.Run "cmd /c """"C:\xampp\php\php.exe"" -d display_startup_errors=0 tools\import.php --active --push >> " & logf & " 2>&1""", 0, True
