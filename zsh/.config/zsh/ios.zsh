xc() { xed . } # Open the folder in Xcode
derived() { rm -rfv ~/Library/Developer/Xcode/DerivedData | pv -l -i 0.2 -N "deleted" > /dev/null } # Wipe DerivedData
pi() { bundle exec pod install } # Run pod install through bundler
cpreviews() { xcrun simctl --set previews delete all } # Delete the SwiftUI preview simulators
simstream() { command simstream "$@" } # Mirror a booted simulator in the terminal, q quits
fixschemes() { # Unsuppress auto-created Xcode schemes
  local f suppressed
  find . \( -path "*/DerivedData/*" -o -path "*/Build/*" -o -path "*/.build/*" \) -prune -o -name xcschememanagement.plist -print | while read -r f; do
    suppressed=$(plutil -extract SuppressBuildableAutocreation raw "$f" 2>/dev/null) || continue
    plutil -remove SuppressBuildableAutocreation "$f" && echo "unsuppressed in $f: ${suppressed//$'\n'/, }"
  done
  echo "done — restart Xcode to regenerate schemes"
}
