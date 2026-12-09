on open theFiles
	repeat with f in theFiles
		set p to POSIX path of f
		try
			set scriptPath to POSIX path of (path to resource "nsea-open")
			do shell script quoted form of scriptPath & " " & quoted form of p
		on error errMsg
			do shell script "echo error: " & quoted form of errMsg & " >> /tmp/nsea-applet.log"
		end try
		exit repeat
	end repeat
end open

on run
	display dialog "Right-click an exam .seb config and choose Open With > nSEA." buttons {"OK"} default button 1 with title "nSEA"
end run
