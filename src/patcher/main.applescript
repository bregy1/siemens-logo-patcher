-- LOGO Patcher: window around patcher.sh. All real work happens there.
property engine : ""
property german : false

on run
	set engine to "/bin/bash " & quoted form of (POSIX path of (path to resource "patcher.sh"))
	try
		set german to (do shell script "/usr/bin/defaults read -g AppleLanguages | /usr/bin/sed -n 2p") contains "de"
	end try
	set target to do shell script engine & " find"
	repeat
		if target is "" then
			set target to askFolder(t("No supported LOGO!Soft Comfort version was found in the usual place. Choose the folder it is installed in.", "Am üblichen Ort wurde keine unterstützte Version von LOGO!Soft Comfort gefunden. Wähle den Ordner, in dem es installiert ist."))
			if target is "" then return
		end if
		set target to showFolder(target)
		if target is "quit" then return
	end repeat
end run

-- Shows one folder and runs the chosen action. Returns the next folder to show, or "quit".
on showFolder(target)
	set r to engineCall("status", target)
	set outcome to valueOf(r, "RESULT")
	set info to valueOf(r, "NAME") & return & t("Installed in: ", "Installiert in: ") & target & return & return
	set bQuit to t("Quit", "Beenden")
	set bOther to t("Other Folder…", "Anderer Ordner…")

	if outcome is "PATCHED" then
		set bOpen to t("Open Program", "Programm öffnen")
		set bMore to t("Options…", "Optionen…")
		set b to button returned of (display dialog info & t("This installation is patched and ready to use.", "Diese Installation ist gepatcht und einsatzbereit.") buttons {bQuit, bMore, bOpen} default button bOpen with title "LOGO Patcher" with icon note)
		if b is bOpen then
			do shell script "/usr/bin/open " & quoted form of (target & "/LOGOComfort.app")
			return "quit"
		else if b is bMore then
			set oOther to t("Choose another folder", "Anderen Ordner wählen")
			set oAgain to t("Install patch again", "Patch erneut installieren")
			set oUndo to t("Undo patch", "Patch rückgängig machen")
			set c to choose from list {oOther, oAgain, oUndo} with title "LOGO Patcher" with prompt t("What would you like to do?", "Was möchtest du tun?")
			if c is false then return target
			if item 1 of c is oOther then return chooseOther(target)
			if item 1 of c is oAgain then return runAction("apply", target)
			return runAction("undo", target)
		end if
		return "quit"
	else if outcome is in {"NOT_PATCHED", "NEEDS_REPAIR", "UPDATE_AVAILABLE"} then
		set bPatch to t("Install Patch", "Patch installieren")
		set msg to t("This version is supported. The patch adds a new launcher. The Siemens program itself is not changed.", "Diese Version wird unterstützt. Der Patch fügt ein neues Startprogramm hinzu. Das Siemens-Programm selbst wird nicht verändert.")
		if outcome is "NEEDS_REPAIR" then set msg to t("The launcher is damaged. Install the patch again to repair it.", "Das Startprogramm ist beschädigt. Installiere den Patch erneut, um es zu reparieren.")
		if outcome is "UPDATE_AVAILABLE" then set msg to t("A newer patch is available for this version.", "Für diese Version gibt es einen neueren Patch.")
		set b to button returned of (display dialog info & msg buttons {bQuit, bOther, bPatch} default button bPatch with title "LOGO Patcher" with icon note)
		if b is bPatch then return runAction("apply", target)
		if b is bOther then return chooseOther(target)
		return "quit"
	end if

	set b to button returned of (display dialog errorText(r, target) buttons {bQuit, bOther} default button bOther with title "LOGO Patcher" with icon caution)
	if b is bOther then return chooseOther(target)
	return "quit"
end showFolder

on runAction(action, target)
	set r to engineCall(action, target)
	set outcome to valueOf(r, "RESULT")
	if outcome is "UNDONE" then
		display dialog t("The patch was removed. The folder is back to how it was before.", "Der Patch wurde entfernt. Der Ordner ist wieder wie vorher.") buttons {"OK"} default button 1 with title "LOGO Patcher" with icon note
		return "quit"
	end if
	if outcome is not "PATCHED" then display dialog errorText(r, target) buttons {"OK"} default button 1 with title "LOGO Patcher" with icon stop
	return target
end runAction

on errorText(r, target)
	set outcome to valueOf(r, "RESULT")
	if outcome is "NOT_A_LOGO_FOLDER" then return t("This folder does not contain LOGO!Soft Comfort:", "Dieser Ordner enthält kein LOGO!Soft Comfort:") & return & target
	if outcome is "SETUP_FOLDER" then return t("This is the Siemens setup folder, not the installation. Run the Siemens setup first, then choose the folder it installed to, usually:", "Das ist der Setup-Ordner von Siemens, nicht die Installation. Führe zuerst das Siemens-Setup aus und wähle dann den Ordner, in den es installiert hat, normalerweise:") & return & "~/Applications/LOGOComfort_V9.0"
	if outcome is "UNSUPPORTED_VERSION" then
		set supported to do shell script engine & " list | /usr/bin/cut -f2"
		return t("There is no patch for this version yet. Nothing was changed.", "Für diese Version gibt es noch keinen Patch. Es wurde nichts verändert.") & return & return & t("Found: ", "Gefunden: ") & valueOf(r, "FOUND_VERSION") & return & t("Supported: ", "Unterstützt: ") & supported
	end if
	if outcome is "WRONG_CHIP" then return t("This is the Apple Silicon version, but this Mac has an Intel processor.", "Das ist die Version für Apple Silicon, dieser Mac hat aber einen Intel-Prozessor.")
	if outcome is "PROGRAM_RUNNING" then return t("LOGO!Soft Comfort is open. Quit it and try again.", "LOGO!Soft Comfort ist geöffnet. Beende es und versuche es erneut.")
	if outcome is "NOT_ALLOWED" then return t("macOS did not allow the change to:", "macOS hat die Änderung nicht erlaubt an:") & return & valueOf(r, "DETAIL") & return & return & t("If LOGOComfort.app is in that folder, move it to the Trash in Finder and try again.", "Falls LOGOComfort.app in diesem Ordner liegt, verschiebe es im Finder in den Papierkorb und versuche es erneut.")
	if outcome is "DOWNLOAD_FLAG" then return t("These files were copied straight from a download, so macOS would block them. Install LOGO!Soft Comfort with the Siemens setup first, then choose that folder.", "Diese Dateien wurden direkt aus einem Download kopiert, deshalb würde macOS sie blockieren. Installiere LOGO!Soft Comfort zuerst mit dem Siemens-Setup und wähle dann diesen Ordner.")
	if outcome is "CHECK_FAILED" then return t("The check after patching failed, so everything was set back. Detail: ", "Die Prüfung nach dem Patchen ist fehlgeschlagen, alles wurde zurückgesetzt. Detail: ") & valueOf(r, "DETAIL")
	return t("Unexpected error: ", "Unerwarteter Fehler: ") & r
end errorText

on chooseOther(current)
	set f to askFolder(t("Choose the installed LOGO!Soft Comfort folder, for example LOGOComfort_V9.0 (not the Siemens setup folder).", "Wähle den installierten Ordner von LOGO!Soft Comfort, zum Beispiel LOGOComfort_V9.0 (nicht den Setup-Ordner von Siemens)."))
	if f is "" then return current
	return f
end chooseOther

on askFolder(msg)
	set start to path to home folder
	try
		set start to (POSIX path of start & "Applications") as POSIX file as alias -- where the Siemens setup installs to
	end try
	try
		set p to POSIX path of (choose folder with prompt msg default location start)
		if p ends with "/" and p is not "/" then set p to text 1 thru -2 of p
		return p
	on error number -128
		return ""
	end try
end askFolder

on engineCall(action, target)
	return do shell script engine & " " & action & " " & quoted form of target & " 2>&1; true"
end engineCall

on valueOf(r, k)
	repeat with l in paragraphs of r
		set l to contents of l
		if l starts with (k & "=") and (count of l) > (count of k) + 1 then return text ((count of k) + 2) thru -1 of l
	end repeat
	return ""
end valueOf

on t(en, de)
	if german then return de
	return en
end t
