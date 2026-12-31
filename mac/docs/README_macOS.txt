AceCheck for Mac - media spec checker for images, audio, video & subtitles
Author: Ace (shuang.liu@transsion.com, Duals@163.com)

REQUIREMENTS
macOS 13 Ventura or later. Works on Apple silicon and Intel Macs.

INSTALL
1. Double-click AceCheck_mac_v<version>.zip to unzip it.
2. Drag AceCheck (AceCheck.app) into your Applications folder.
3. First launch: the app is not notarized by Apple, so macOS warns that it can't verify the developer.
   - In Applications, right-click (or Control-click) AceCheck > Open > Open.
   - If there is no Open button (macOS 15 and later): double-click once and click Done, then go to
     System Settings > Privacy & Security, scroll down to AceCheck and click "Open Anyway".
   After that it opens normally.

USE
- Click + to add files, or the folder button to add whole folders (sub-folders included).
  You can also drag files/folders into the window or onto the Dock icon.
  Or copy files/folders in Finder and press Cmd+V in AceCheck (or right-click the list > Paste files).
- Files are checked as soon as they are added. Pick the check standard from the toolbar menu
  (default: CMS Material Acceptance Standard); changing it re-checks everything.
- Select a file to see rule-by-rule results and all parameters on the right. Right-click for more.
- "Export report" saves a CSV file (opens in Excel / Numbers).
- The gear menu has Standards, Re-check all, Clear list, Check for updates and About.
- The 中文 / EN button switches the interface language.

MEDIA ENGINE
Since v1.0.6 AceCheck ships a minimal ffprobe / ffmpeg (the same build as the Windows version, LGPL,
see ffmpeg-LICENSE.txt). No Homebrew needed: MKV, WebM, AVI, WMV, FLV, OGG etc. are read and the results
match the Windows version. If the bundled tools can't run, AceCheck falls back to macOS AVFoundation.

THUMBNAILS (v1.0.6+)
A thumbnail is shown before each file name, using the same rule as the CMS review window and the Windows
version: videos use their embedded cover; otherwise the first frame in the first 10 s that isn't solid
black / white / one color; if all of it is, the middle frame (hover to see the time). Images show a small
preview; audio and subtitles show a format icon.

STANDARDS
Same as the Windows version. Presets can only be "saved as new". Standards can be imported/exported
as .json and shared between the Windows and Mac versions.
Rules can only be changed after clicking "Edit". In view mode, right-click a rule to copy its value, the row
or all rules (pastes into Excel). "Download" saves the standard as Excel / PDF / CSV / HTML / PNG.
Each standard has a version (e.g. V2.1) shown in the list and in downloaded titles and file names, so it
can be kept in step with CMS. Raise it when you change the rules; built-in presets update automatically.
CMS standard sync (v1.0.5+): at launch and on Check for updates, AceCheck fetches the latest standard published by CMS
and replaces the built-in CMS standard when a newer version is out; offline, it uses the last copy it fetched.
Stored in ~/Library/Application Support/AceCheck/standards.json

UPDATES
AceCheck checks for updates 5 s after launch. When one is available, a blue "New version v..." button appears
at the bottom right; one click downloads it, replaces the app and reopens it.
(Keep AceCheck in Applications - it can't replace itself when opened straight from Downloads.)

UNINSTALL
Quit AceCheck and drag it from Applications to the Trash. To remove settings as well, delete
~/Library/Application Support/AceCheck.
