# Remove Duplicates for Windows

> [!WARNING]
> **Development Status: Untested**
>
> This application has not yet been tested on Windows.
> Functionality, Windows PowerShell compatibility, graphical
> interface behaviour, duplicate detection, file movement,
> archive verification and logging remain unverified.
>
> Do not use this application on important or production data.
> Test using disposable copies of files first.
> Use entirely at your own risk.
A standalone Windows utility for identifying and removing duplicate files from directories using SHA-256 hashing and byte-for-byte content comparison.

The application provides a native Windows graphical interface built entirely in PowerShell, with configurable settings, optional archive compression and persistent activity logging.

Designed for cleaning up accidental file duplication in document collections, photographs, media libraries, backups and locally synchronized cloud storage such as OneDrive.

## Features

- Native Windows Forms graphical interface.
- Recursive file scanning.
- File-size grouping to reduce unnecessary hash calculations.
- SHA-256 hash-based duplicate detection.
- Byte-for-byte content verification.
- Duplicate detection regardless of filename or extension.
- Retain either the oldest or newest created file.
- Bulk review by four duplicate categories, with optional individual overrides.
- Default selection protects cross-directory matches and only suggests obvious same-directory copies.
- Confirmation before file movement.
- Preserve original relative directory structures.
- Automatic filename collision handling.
- Optional ZIP compression.
- SHA-256 archive verification before cleanup.
- Persistent timestamped activity logging.
- Automatic loading and saving of JSON settings.
- Configurable graphical interface using JSON.
- Modular, reusable PowerShell functions.
- No third-party dependencies.

## Requirements

- Windows 10 or Windows 11.
- Windows PowerShell 5.1.
- Windows Forms and .NET Framework.
- Read access to the source directory.
- Write access to the removed-files directory, configuration directory and log file.

No Python, Bash, WSL or additional software installation is required.

## Project Structure

```text
PowerShellDuplicateRemovalTool/
├── PowerShellDuplicateRemovalTool.bat
├── PowerShellDuplicateRemovalTool.ps1
├── README.md
├── config/
│   ├── ReviewFormLayout.json
│   ├── FormLayout.json
│   └── PowerShellDuplicateRemovalTool.json
└── modules/
    ├── ArchiveUtils.psm1
    ├── ConfigUtils.psm1
    ├── DuplicateUtils.psm1
    ├── FileUtils.psm1
    ├── FormUtils.psm1
    ├── LoggingUtils.psm1
    └── ReviewUtils.psm1
```

## Installation

1. Clone or download the repository from GitHub.
2. Extract the application into a writable directory if downloaded as a ZIP file.
3. Double-click `PowerShellDuplicateRemovalTool.bat`.

The batch file launches the PowerShell application and opens the graphical interface.

Administrator privileges are not normally required when processing directories accessible to the current user.

## Usage

### 1. Select Directories

Use the Browse buttons to select:

- **Source directory** — the directory to recursively scan for duplicate files.
- **Removed files directory** — the directory where duplicate files will be moved.
- **Log file** — the file used to record application activity.

The source and removed-files directories must not overlap. The log file must be located outside both directories.

### 2. Configure Duplicate Retention

Select which file to retain when identical files are found.

| Option | Description |
|---|---|
| Keep oldest created file | Retains the oldest-created copy and moves newer duplicates. |
| Keep newest created file | Retains the newest-created copy and moves older duplicates. |

Creation timestamps break ties between non-copy candidates, not whether files are duplicates.

### 3. Configure Compression

Optionally enable **Compress moved duplicates and verify before cleanup** and provide an archive name.

When enabled, the application creates a ZIP archive containing the files moved during the current run.

Archive contents are verified against the original SHA-256 hashes before the uncompressed copies are deleted.

When disabled, duplicate files remain uncompressed in the removed-files directory.

### 4. Run the Application

| Button | Description |
|---|---|
| Find duplicates | Scans the source directory and displays duplicate files without moving them. |
| Run | Scans, opens bulk review, requests confirmation, moves selected duplicates and optionally compresses them. |
| Save settings | Saves the current configuration. |
| Close | Closes the application. |

A progress bar, status message and output window display processing activity.

## Configuration

### PowerShellDuplicateRemovalTool.json

Located at:

```text
config/PowerShellDuplicateRemovalTool.json
```

The application uses a single job configuration, which is automatically loaded at startup.

Settings can be modified directly in the JSON file or through the graphical interface.

### Example Configuration

```json
{
  "duplicate_keys": {
    "source_directory": "C:/Users/User/Documents",
    "removed_files_directory": "C:/Users/User/RemovedDuplicates",
    "remove_latest_creation_date": true,
    "compress_removed_files": false,
    "archive_name": "RemovedDuplicates",
    "log_file": "C:/Users/User/Logs/PowerShellDuplicateRemovalTool.log"
  }
}
```

### Configuration Keys

| Key | Description |
|---|---|
| `source_directory` | Directory to recursively scan for duplicate files. |
| `removed_files_directory` | Destination directory for duplicate files. Must be separate from the source directory. |
| `remove_latest_creation_date` | `true` retains the oldest-created file. `false` retains the newest-created file. |
| `compress_removed_files` | `true` enables ZIP compression, verification and cleanup. `false` retains uncompressed duplicate files. |
| `archive_name` | Filename used for the generated ZIP archive. Required when compression is enabled. |
| `log_file` | Path to the activity log. Must have a `.log` extension and be outside both processing directories. |

Forward slashes can be used in JSON directory paths. Backslashes must be escaped according to JSON syntax.

## Duplicate Detection

Duplicate files are identified by their binary contents rather than their filenames.

The detection process:

1. Recursively discovers files within the source directory.
2. Groups files by their size.
3. Calculates SHA-256 hashes for files within matching size groups.
4. Performs byte-for-byte comparison of files with matching hashes.
5. Retains a non-copy-looking file in each directory where possible, using the configured creation-date preference to break ties.
6. Classifies remaining verified matches into four review categories.

Before moving a duplicate, the application rechecks its contents against the retained file to detect changes occurring after the initial scan.

| File Property | Used for Duplicate Detection |
|---|---|
| File size | Yes |
| SHA-256 hash | Yes |
| Binary contents | Yes |
| Filename | No |
| File extension | No |
| Directory location | No |
| Creation date | Retention policy only |

Files with identical names but different contents are not considered duplicates.

## Bulk Duplicate Review

Both Find duplicates and Run display the review window. Find duplicates is preview-only; Run permits movement after review and confirmation. The four mutually exclusive categories count candidates, not the final retained file in each verified content group.

| Category | Default |
|---|---|
| Same directory - obvious copies | Selected |
| Same directory - different filenames | Keep |
| Different directories - same filename | Keep |
| Different directories - different filenames | Keep |

Obvious copies require a verified identical original-looking filename in the same directory, such as `Invoice.pdf` and `Invoice (1).pdf`, `Invoice - Copy.pdf` or `Copy of Invoice.pdf`. Empty files are not automatically selected. Cross-directory categories compare each directory's retained candidate to the final group anchor. The oldest/newest preference is used among non-copy candidates. Names are heuristics, not evidence that a path is unused.

Use the category checkboxes or the three bulk buttons to select thousands of candidates in one action. The details list allows individual overrides. The totals and proposed operation update with the selection. The initial retained path may change if it is also selected; the execution plan resolves the chain to a retained file before any movement. At least one file per verified content group remains. Selecting cross-directory candidates may remove a directory's final local copy; selecting same-directory candidates alone never does so.

Selections reset to obvious copies on every scan; no new persistent configuration keys are required. The displayed size is logical file size, not a guarantee of disk space reclaimed. The existing destination and archive handling is unchanged.

## File Movement

Duplicate files are moved into the removed-files directory while preserving their original relative directory structure.

For example, consider the following source directory:

```text
Source/
├── Documents/
│   └── Invoice.pdf
├── Backups/
│   └── Invoice.pdf
└── OldDocuments/
    └── Invoice-copy.pdf
```

By default all three paths remain untouched. If you explicitly select the cross-directory candidates and the copy in `Documents` is retained, the resulting directories will be:

```text
Source/
└── Documents/
    └── Invoice.pdf

RemovedDuplicates/
├── Backups/
│   └── Invoice.pdf
└── OldDocuments/
    └── Invoice-copy.pdf
```

Existing destination files are not overwritten. Numeric suffixes are added when filename collisions occur.

## Archive Compression

When compression is enabled, the application:

1. Creates a ZIP archive in the removed-files directory.
2. Preserves the relative directory structure inside the archive.
3. Verifies the number of archived files.
4. Verifies archived file contents using SHA-256 hashes.
5. Removes the uncompressed copies following successful verification and applicable file checks.

If an archive with the configured name already exists, a unique timestamp-based suffix is added to prevent overwriting it.

Only files moved during the current run are included in the archive. Previously removed files are not automatically compressed.

## Activity Logging

The application writes timestamped processing information to the selected log file as well as displaying activity in the graphical interface.

The log records:

- Processing start and completion.
- Source and destination directories.
- Selected processing settings.
- Total files discovered.
- Duplicate and retained file paths.
- Original and destination paths for moved files.
- Archive verification and cleanup activity.
- Skipped files and directories.
- Errors and cancellations.

Existing log files are appended to rather than overwritten, providing a history of previous runs.

The log file is required for scanning and processing. If the log cannot be opened, processing stops before any source files are moved.

Errors occurring before the log file is opened are displayed in the graphical interface.

## Graphical Interface Configuration

The graphical interface is defined separately from the application logic.

```text
config/FormLayout.json
```

This file defines:

- Window title.
- Window dimensions.
- Font and font size.
- Window properties.
- Control types and names.
- Labels and button text.
- Control positions and dimensions.
- Additional Windows Forms properties.

The interface can be modified without changing the PowerShell form creation functions.

### Example Control Definition

```json
{
  "name": "BrowseSource",
  "type": "Button",
  "text": "Browse...",
  "x": 665,
  "y": 40,
  "width": 108,
  "height": 30
}
```

Control names must remain consistent with the application's event bindings.

## Application Architecture

The application follows a modular, configuration-driven architecture.

Constants are defined at the top of the main script, followed by function definitions and an explicit `Main` function.

The `Main` function initializes the application and passes configuration values and application state into the relevant functions.

Reusable functions receive their required values through parameters rather than depending directly on application-specific global constants.

### Module Responsibilities

| Module | Responsibility |
|---|---|
| `PowerShellDuplicateRemovalTool.ps1` | Application constants, initialization, event handling, processing workflow and main entry point. |
| `FileUtils.psm1` | File discovery, path validation, SHA-256 hashing and binary comparison. |
| `DuplicateUtils.psm1` | Duplicate detection, retention selection and file movement. |
| `ArchiveUtils.psm1` | ZIP compression, archive verification and cleanup. |
| `ConfigUtils.psm1` | JSON configuration loading and saving. |
| `FormUtils.psm1` | Reusable Windows Forms creation, controls, browsing dialogs and progress updates. |
| `LoggingUtils.psm1` | Log file validation, initialization and timestamped logging. |

### Application Workflow

```mermaid
flowchart TD
    A[PowerShellDuplicateRemovalTool.bat] --> B[Main]
    B --> C[Initialize Application]
    C --> D[Load JSON Configuration]
    D --> E[Initialize Graphical Interface]
    E --> F[Select Action]
    F --> G[Validate Directories and Log File]
    G --> H[Find Duplicate Files]
    H --> I{Duplicates Found?}
    I -->|No| O[Complete]
    I -->|Yes| J{Move Requested?}
    J -->|No| O
    J -->|Yes| K{Confirm Movement?}
    K -->|No| P[Cancel Processing]
    K -->|Yes| L[Move Duplicate Files]
    L --> M{Compression Enabled?}
    M -->|No| O
    M -->|Yes| N[Create ZIP Archive]
    N --> Q[Verify Archive Contents]
    Q --> R[Cleanup Verified Files]
    R --> O
```

Processing activity is recorded in the log file throughout the workflow.

## OneDrive and Cloud Storage

The application can be used to identify accidental duplicate files within locally synchronized cloud storage directories.

When using OneDrive:

1. Select **Always keep on this device** to download files locally.
2. Allow synchronization and downloading to complete.
3. Pause synchronization before processing.
4. Select a removed-files directory outside OneDrive.
5. Select a log file outside the processing directories.
6. Run **Find duplicates** and review the results.
7. Run the duplicate removal operation.
8. Verify the remaining and removed files.
9. Resume synchronization.

Moving files outside a synchronized directory will result in their removal from the corresponding cloud location when synchronization resumes.

## Repeat Processing

The application can be run repeatedly against the same source directory.

After successful duplicate removal, a subsequent scan should report zero duplicate files unless new duplicate files have been introduced or existing files have changed.

When no duplicates are found, file movement and compression are skipped.

## Safety and Limitations

- Duplicate files may be intentionally stored in different locations.
- Do not process Windows system directories, installed applications or software development projects without understanding their file dependencies.
- `.git` directories and recognized filesystem links are skipped.
- Online-only files identified by their Offline attribute cause processing to stop.
- Entire drive roots and share roots are not accepted as processing directories.
- Source and removed-files directories must not overlap.
- Files should not be modified while processing is underway.
- Previously completed file movements are not automatically rolled back if an error occurs.
- If processing fails, review the log file and removed-files directory before running the application again.
- Maintain an independent backup of important data.

## Testing Status

The application is designed for Windows PowerShell 5.1 and Windows Forms.

Windows runtime and graphical interface testing are currently outstanding. Test the application using disposable copies of files before processing important data.

## Contributing

Bug reports, feature requests and improvements are welcome through GitHub Issues and pull requests.

## Review regression test

On Windows, run `powershell.exe -NoProfile -File .\tests\Test-DuplicateReview.ps1` from the project directory. The test creates and removes a disposable temporary tree and checks default classification, retention and movement. It does not exercise the GUI. This test has not been executed in the Linux packaging environment.
