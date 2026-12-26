<img src="Resources/logo.png" width="96" alt="Strata icon">

# Strata

A native Mac app that shows what is taking up space on your disk, including hidden files and system folders that Finder doesn't show.

- **Contents:** an interactive chart and list of any folder, largest first
- **Largest:** the biggest files anywhere below the current folder
- **Hidden:** hidden files and folders, such as caches
- **Duplicates:** files over 1 MB with identical contents
- Search, reveal in Finder, and move to Trash (always asks first)
- English and Turkish

Sizes are the space files actually occupy on disk.

## Build

Requires macOS 14 or later and Xcode.

```bash
./build.sh
```

```bash
open dist/Strata.app
```

Run the tests with `swift test`.

## Permissions

Strata works without special permissions, but macOS asks before it reads folders such as Desktop, Documents and Downloads. Folders it can't read are counted and reported in the app.

To allow everything at once, add `dist/Strata.app` under **System Settings → Privacy & Security → Full Disk Access**, then reopen Strata.

The app is signed locally, without a developer account, so macOS treats each modified build as a new app and asks again. If you rebuild, remove the old Strata entry from the list and add the new one.

## Known limits

- Files with several hard links are counted once per name, so totals can be slightly high.
- Scanning a whole disk with millions of files can use several gigabytes of memory.

## License

[MIT](LICENSE)
