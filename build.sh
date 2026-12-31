#!/bin/bash
# The repository is public so that the Mac costs nothing. The game is not: it comes in encrypted (EXPORT_KEY) and the logs leave
# encrypted. Whatever is printed here can be read by everybody, so nothing about the Apple account may be printed.
# open: decrypts and unpacks the project. seal: packs and encrypts the logs.
# ready: is everything there that the upload needs? Asked first, because compiling takes most of the time.
# archive: compiles the exported project without signing. upload: signs that archive and sends it to App Store Connect.
# simulate: compiles the export for the iPhone simulator and lets the game do the parts named in PARTS there.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p logs
ARCHIVE="$PWD/HalkaliTur.xcarchive"
PLACEHOLDER=com.example.halkalitur

crypt() { openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -md sha256 -salt -pass env:EXPORT_KEY "$@"; }

open() {
  : "${EXPORT_KEY:?the secret EXPORT_KEY is not set: publish.sh does that}"
  mkdir project
  crypt -d -in xcode.enc | tar -xzf - -C project
  rm xcode.enc
  ls project | head -40
  df -h . | tail -1
}

seal() { tar -czf - logs | crypt -e -out logs.enc; }

# Keeps everything a command says for the encrypted logs. Compilers quote the game's code and signing names the owner of the
# account, so only the outcome is shown.
run() {
  local name="$1" status=0; shift
  "$@" > "logs/$name.log" 2>&1 || status=$?
  if [ $status -eq 0 ]; then echo "$name: done"
  else echo "error: $name failed ($status), $(grep -cE '(^|[^a-z])error:' "logs/$name.log" || true) error lines. Read them with Tools/ios/logs.sh"; fi
  return $status
}

ready() {
  local name missing=
  for name in TEAM_ID BUNDLE_ID ASC_KEY_P8 ASC_KEY_ID ASC_ISSUER_ID; do
    if [ -z "${!name:-}" ]; then missing="$missing $name"; fi
  done
  if [ -n "$missing" ]; then echo "error: not set in Settings > Secrets and variables > Actions:$missing"; exit 1; fi
  case "$ASC_KEY_P8" in
    *"BEGIN PRIVATE KEY"*"END PRIVATE KEY"*) ;;
    *) echo "error: ASC_KEY_P8 must be the whole text of the .p8 file, with its BEGIN and END lines"; exit 1 ;;
  esac
  if [[ ! "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then echo "error: TEAM_ID must be the ten characters of the membership page"; exit 1; fi
  if [[ ! "$BUNDLE_ID" =~ ^[A-Za-z0-9.-]+$ ]]; then echo "error: BUNDLE_ID may hold letters, digits, dots and hyphens only"; exit 1; fi
  echo "everything is there"
}

# Windows knows no executable bit: the scripts and Unity's compilers for the Mac need theirs back.
executable() {
  find project -name '*.sh' -exec chmod +x {} +
  find project/Il2CppOutputProject/IL2CPP/build -type f ! -name '*.*' -exec chmod +x {} +
}

archive() {
  xcodebuild -version
  executable
  cd project
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" Info.plist
  if [ -n "${BUNDLE_ID:-}" ]; then
    sed -i '' "s/$PLACEHOLDER/$BUNDLE_ID/g" Unity-iPhone.xcodeproj/project.pbxproj
  elif [ "$MODE" = testflight ]; then
    echo "error: the secret BUNDLE_ID is not set"; exit 1
  fi
  echo "version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist) ($BUILD_NUMBER)"
  cd ..
  run archive xcodebuild archive -project project/Unity-iPhone.xcodeproj -scheme Unity-iPhone -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -derivedDataPath derived \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=
  local app; app=$(ls -d "$ARCHIVE"/Products/Applications/*.app)
  echo "warnings in our own plug-ins: $(grep -cE 'HT[A-Za-z]*\.mm.*warning:' logs/archive.log || true)"
  /usr/libexec/PlistBuddy -c "Print" "$app/Info.plist" | tee logs/info.txt | grep -E "CFBundleVersion|CFBundleShortVersion|MinimumOSVersion|DTXcode |DTSDKName|Encryption"
  du -sm "$app" "$app"/* | sort -rn | sed -n 1,12p | tee logs/size.txt
  find "$app" -name '*.xcprivacy'
}

upload() {
  # Packages named test-* are for internal testers only, so that none of them is submitted to the store by accident.
  local internal=true; case "$EXPORT" in store-*) internal=false ;; esac
  local key="$RUNNER_TEMP/asc.p8"
  trap 'rm -f "$RUNNER_TEMP/asc.p8"' EXIT
  (umask 077; printf '%s\n' "$ASC_KEY_P8" > "$key")
  cat > options.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>uploadSymbols</key><true/>
  <key>testFlightInternalTestingOnly</key><$internal/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
  local status=0
  run upload xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist options.plist -exportPath out \
    -allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" || status=$?
  # What Apple's servers answered is only in here.
  cp -R "${TMPDIR:-/tmp}"/*.xcdistributionlogs logs/ 2>/dev/null || true
  return $status
}

simulate() {
  if [[ ! "$PARTS" =~ ^(drive|touch|test|states|\ )+$ ]]; then echo "error: the parts are drive, touch, test and states"; exit 1; fi
  xcodebuild -version
  executable
  run compile xcodebuild build -project project/Unity-iPhone.xcodeproj -scheme Unity-iPhone -configuration Release \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath derived ARCHS=arm64 CODE_SIGNING_ALLOWED=NO
  local app; app=$(find derived/Build/Products -maxdepth 2 -name '*.app' -print -quit)
  local id; id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
  local phone; phone=$(xcrun simctl create halkali "$DEVICE")
  run boot xcrun simctl bootstatus "$phone" -b
  run install xcrun simctl install "$phone" "$app"
  local data; data=$(xcrun simctl get_app_container "$phone" "$id" data)
  local part failed=0
  for part in $PARTS; do play "$part" || failed=1; done
  cp -R ~/Library/Logs/DiagnosticReports logs/crashes 2>/dev/null || true
  return $failed
}

# One start of the game, until it ends by itself or time is up. Uses the variables of simulate.
play() {
  local part="$1" start=$SECONDS second=0 next=0 to="logs/$1" pid arguments folder said picture
  case "$part" in
    drive) arguments="-htBenchmark 60 -htShots" ;;
    touch) arguments="-htBenchmark 10 -htTouch -htShots" ;;
    # Twice, because an old game that stays in memory shows only when the test starts the next one.
    test) arguments="-htBenchmark 10 -htDeviceTest 2 -htShots" ;;
    states) arguments="-htBenchmark 10 -htStates" ;;
  esac
  mkdir -p "$to"
  # The game never sees arguments given to "launch", so they go in its environment.
  SIMCTL_CHILD_HT_ARGS="$arguments" xcrun simctl launch --console-pty "$phone" "$id" > "$to/console.txt" 2>&1 &
  pid=$!
  while [ $second -lt 1500 ] && kill -0 $pid 2>/dev/null; do
    # What the phone itself shows, with its notch: the first seconds, then now and then.
    if [ $second -ge $next ]; then
      xcrun simctl io "$phone" screenshot --type=jpeg --mask=black "$to/phone_$(printf %03d $second).jpg" >/dev/null 2>&1 || true
      next=$((second < 20 ? second + 2 : second + 20))
    fi
    sleep 1; second=$((SECONDS - start))
  done
  xcrun simctl terminate "$phone" "$id" 2>/dev/null || true
  kill $pid 2>/dev/null || true
  folder="$data/Library/Caches/Benchmark"
  for picture in "$folder"/*.png; do
    if [ -f "$picture" ]; then sips -s format jpeg --resampleHeight 1000 "$picture" --out "$to/$(basename "$picture" .png).jpg" >/dev/null 2>&1 || true; fi
  done
  cp "$data/Documents/device-test.txt" "$to/" 2>/dev/null || true
  said=$(grep -ho '\[HT\] Benchmark finished, exceptions [0-9]*' "$to/console.txt" | tail -1 || true)
  echo "$part after $second s: ${said:-did not finish}, $(ls "$to"/*.jpg 2>/dev/null | wc -l | tr -d ' ') pictures"
  [ "$said" = "[HT] Benchmark finished, exceptions 0" ]
}

"$1"
