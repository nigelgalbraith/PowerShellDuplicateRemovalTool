# Remove Duplicates for Windows

A standalone Windows utility for identifying, removing and restoring duplicate files using SHA-256 hashing and byte-for-byte content comparison.

The application provides a native Windows graphical interface built entirely in PowerShell, with configurable settings, bulk duplicate review, optional ZIP compression, file restoration and persistent activity logging.

Designed for cleaning up accidental file duplication in document collections, photographs, media libraries, backups and locally synchronized cloud storage such as OneDrive.

## Development Status

Working and tested on Windows using Windows PowerShell 5.1.

The application remains under active development.

## Features

### Duplicate Detection

- Recursive file scanning.
- File-size grouping to reduce unnecessary hash calculations.
- SHA-256 hash-based duplicate detection.
- Byte-for-byte content verification.
- Duplicate detection regardless of filename or extension.
- Configurable oldest or newest file retention preference.
- Four duplicate review categories.
- Bulk selection and individual file overrides.
- Default selection of obvious same-directory copies.
- Preview-only duplicate scanning.
- Confirmation before file movement.

### File Movement and Compression

- Preservation of original relative directory structures.
- Automatic filename collision handling.
- Protection against overwriting existing destination files.
- Optional ZIP archive compression.
- SHA-256 archive verification before cleanup.
- Automatic generation of unique archive names.
- Cleanup of affected empty source directories.
- Cleanup of newly created empty destination directories following successful archive verification.

### File Restoration

- Restore previously removed duplicate files.
- Restore from ZIP archives or uncompressed backups.
- Automatically generated JSON restore manifests.
- Recovery of original filenames following destination filename collisions.
- Recreation of missing original directories.
- Restore preview and confirmation.
- Detection of identical existing files.
- Detection of conflicting files.
- SHA-256 verification of restored file contents.
- Preservation of backup files and ZIP archives.
- Support for older backups without restore manifests.

### Application Interface

- Native Windows Forms graphical interface.
- Resizable application and review windows.
- Configurable fonts, colours and control properties.
- Percentage-based control positioning and sizing.
- Progress bar and processing status.
- Persistent timestamped activity logging.
- Automatic loading and saving of JSON settings.
- Modular PowerShell architecture.
- No third-party dependencies.

## Requirements

- Windows 10 or Windows 11.
- Windows PowerShell 5.1.
- Windows Forms and .NET Framework.
- Read and write access to the processing directories.
- Write access to the configuration directory and log file.

No Python, Bash, WSL or additional software installation is required.

Administrator privileges are not normally required when processing directories accessible to the current user.

## Project Structure

```text
PowerShellDuplicateRemovalTool/
├── PowerShellDuplicateRemovalTool.bat
├── PowerShellDuplicateRemovalTool.ps1
├── README.md
├── LICENSE
├── config/
│   ├── FormLayout.json
│   ├── ReviewFormLayout.json
│   ├── PowerShellDuplicateRemovalTool.json
│   └── PowerShellDuplicateRemovalTool-Template.json
└── modules/
    ├── ArchiveUtils.psm1
    ├── ConfigUtils.psm1
    ├── DuplicateUtils.psm1
    ├── FileUtils.psm1
    ├── FormUtils.psm1
    ├── LoggingUtils.psm1
    ├── RestoreUtils.psm1
    └── ReviewUtils.psm1
```

The `config` directory contains application settings and graphical interface definitions.

The `modules` directory contains reusable PowerShell functions.

Restore manifests, removed files and ZIP archives are generated in the user-selected removed-files directory.

## Installation

1. Clone or download the repository from GitHub.
2. Extract the application into a writable directory if downloaded as a ZIP file.
3. Open the `config` directory.
4. If `PowerShellDuplicateRemovalTool.json` does not exist, copy `PowerShellDuplicateRemovalTool-Template.json` and rename the copy to `PowerShellDuplicateRemovalTool.json`.
5. Double-click `PowerShellDuplicateRemovalTool.bat`.

The batch file launches the application using Windows PowerShell with STA mode enabled.

The application can also be launched from a command prompt:

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File ".\PowerShellDuplicateRemovalTool.ps1"
```

Existing configuration settings may contain paths from another computer. Update these paths through the graphical interface before processing files.

## Usage

### 1. Select Directories

Use the Browse buttons to select the following locations:

| Setting | Description |
|---|---|
| Source directory | Directory to recursively scan for duplicate files. |
| Removed files directory | Directory where selected duplicate files and restore information will be stored. |
| Log file | File used to record application activity. |

The source directory must exist.

The removed-files directory must be separate from the source directory. Neither directory can be located inside the other.

The log file must use an absolute path, have a `.log` extension and be located outside both processing directories.

For example:

```text
Source:
C:\Users\User\Pictures

Removed files:
C:\Users\User\RemovedDuplicates

Log file:
C:\Users\User\Logs\DuplicateRemoval.log
```

Required destination and log directories are created during processing where necessary.

### 2. Configure Duplicate Retention

Select which creation date should be preferred when choosing between suitable retained files.

| Option | Description |
|---|---|
| Keep oldest created file | Prefers the oldest-created file. |
| Keep newest created file | Prefers the newest-created file. |

Creation timestamps are used as part of the retention policy.

They are not used to determine whether files are duplicates.

Original-looking filenames and directory-specific retained copies are also considered.

### 3. Configure Compression

Optionally enable:

**Compress moved duplicates and verify before cleanup**

Provide an archive name when compression is enabled.

For example:

```text
RemovedDuplicates
```

The application adds the `.zip` extension automatically.

When compression is disabled, removed duplicate files remain uncompressed in the removed-files directory.

### 4. Application Controls

| Button | Description |
|---|---|
| Find duplicates | Scans and displays duplicate candidates without moving files. |
| Run | Scans, opens duplicate review and moves selected duplicates following confirmation. |
| Restore | Restores previously removed duplicate files. |
| Save settings | Saves the current configuration without processing files. |
| Close | Closes the application. |

A progress bar, status message and activity window display processing information.

### 5. Find Duplicates

Click **Find duplicates** to scan the source directory.

The duplicate review window displays:

- Total duplicate candidates.
- Selected duplicate candidates.
- Selected data size.
- Duplicate categories.
- Individual file paths.
- Proposed retained file paths.
- Selection status.

Find duplicates is a preview-only operation.

No source files are moved or deleted.

### 6. Remove Duplicates

1. Configure the source and removed-files directories.
2. Select the log file.
3. Select the retention preference.
4. Enable compression if required.
5. Click **Run**.
6. Review the duplicate candidates.
7. Select the required categories or individual files.
8. Click **Move selected files**.
9. Confirm the operation.
10. Review the completed processing log.

Selected duplicate files are moved into the removed-files directory while preserving their relative directory structure.

## Duplicate Detection

Duplicate files are identified by their binary contents rather than their filenames.

The detection process:

1. Recursively discovers files within the source directory.
2. Groups files by size.
3. Calculates SHA-256 hashes for files within matching size groups.
4. Groups files with matching hashes.
5. Performs byte-for-byte content comparison.
6. Identifies suitable retained files.
7. Classifies verified duplicate candidates.
8. Constructs a movement plan from the user's selection.

Before moving a duplicate, the application rechecks its hash and compares its contents against the retained file.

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

Filenames and directory locations are used for classification and retention decisions after identical contents have been established.

## Duplicate Review

Both Find duplicates and Run display the duplicate review window.

Duplicate candidates are divided into four categories.

| Category | Default Selection |
|---|---|
| Same directory - obvious copies | Selected |
| Same directory - different filenames | Not selected |
| Different directories - same filename | Not selected |
| Different directories - different filenames | Not selected |

Only obvious same-directory copies are selected automatically.

### Obvious Copies

The application recognizes common Windows duplicate filename patterns.

For example:

```text
Invoice.pdf
Invoice (1).pdf
Invoice - Copy.pdf
Copy of Invoice.pdf
```

A file is only classified as an obvious copy when a corresponding original-looking filename exists in the same directory and the contents have been verified as identical.

Empty files are not automatically classified as obvious copies.

### Bulk Selection Controls

| Button | Description |
|---|---|
| Select obvious copies | Selects obvious same-directory copies. |
| Select same-directory duplicates | Selects both same-directory duplicate categories. |
| Clear selection | Clears all selected candidates. |
| Move selected files | Continues to movement confirmation when running the removal operation. |
| Cancel | Closes the review window without proceeding. |

Category checkboxes allow entire groups of candidates to be selected or deselected.

Individual files can also be selected or deselected in the details list.

The selected file count and data size update as the selection changes.

Selecting same-directory candidates alone preserves a local copy within each directory.

Selecting cross-directory candidates may remove a directory's final local copy.

The execution plan resolves retained-file relationships before movement to ensure that at least one verified file remains in each selected content group.

Selections reset to obvious copies on each new scan.

## File Movement

Selected duplicate files are moved into the removed-files directory.

The original relative directory structure is preserved.

For example:

```text
Source/
├── Documents/
│   └── Invoice.pdf
├── Backups/
│   └── Invoice.pdf
└── OldDocuments/
    └── Invoice-copy.pdf
```

If the files have identical contents, the cross-directory candidates are available for selection.

If the copy in `Documents` is retained and the other candidates are selected, the resulting directory structure will be:

```text
Source/
└── Documents/
    └── Invoice.pdf

RemovedDuplicates/
├── Backups/
│   └── Invoice.pdf
├── OldDocuments/
│   └── Invoice-copy.pdf
└── RestoreManifest_<timestamp>_<identifier>.json
```

### Filename Collisions

Existing destination files are not overwritten.

If a destination filename already exists, a numeric suffix is added.

For example:

```text
Invoice.pdf
Invoice_1.pdf
Invoice_2.pdf
```

The restore manifest records the original filename and actual stored filename.

This allows renamed backup files to be restored using their original names.

## Empty Directory Cleanup

After duplicate files have been moved, the application checks affected source directories for remaining files.

The cleanup process:

- Examines directories affected by successful file movement.
- Includes affected parent directories.
- Processes the deepest directories first.
- Removes directories only when they are empty.
- Preserves unrelated pre-existing empty directories.
- Preserves the source root directory.
- Rejects reparse points during directory removal.

When compression is enabled, newly created destination directories are also checked after successful archive verification and removal of the uncompressed backup files.

Pre-existing destination directories are preserved.

The removed-files root directory is not deleted.

## Archive Compression

When compression is enabled, the application:

1. Creates a ZIP archive containing files moved during the current run.
2. Preserves their relative directory structure inside the archive.
3. Verifies the number of archive entries.
4. Verifies archived file contents using SHA-256 hashes.
5. Updates the restore manifest to reference the verified archive.
6. Rechecks and removes the verified uncompressed backup files.
7. Cleans newly created empty destination directories affected by the operation.

For example:

```text
RemovedDuplicates/
├── RemovedDuplicates.zip
└── RestoreManifest_<timestamp>_<identifier>.json
```

The ZIP archive may contain:

```text
RemovedDuplicates.zip
├── Backups/
│   └── Invoice.pdf
└── OldDocuments/
    └── Invoice-copy.pdf
```

If an archive with the configured name already exists, a timestamp and unique identifier are added to the new archive filename.

Existing archives are not overwritten.

Only files moved during the current operation are included in the archive.

Previously removed files are not automatically compressed.

If archive creation or verification fails, the application stops before the normal archived-file cleanup stage.

## Restore Manifests

A restore manifest is generated during duplicate removal.

Manifest filenames use the following format:

```text
RestoreManifest_<timestamp>_<identifier>.json
```

The manifest records the relationship between the original files and their backup locations.

Each manifest contains:

- Manifest version.
- Creation timestamp.
- Original source directory.
- Removed-files directory.
- Original file paths.
- Stored backup paths.
- SHA-256 file hashes.
- File sizes.
- Backup storage type.
- ZIP archive entry names where applicable.

Recovery mappings are recorded before individual files are moved.

When compression is enabled, the manifest is updated after successful archive verification and before the uncompressed backup files are removed.

Restore manifests use absolute paths and are associated with their original source and removed-files directories.

Keep each restore manifest together with its corresponding backup files or ZIP archive.

## File Restoration

The Restore button allows previously removed duplicate files to be copied back to their original locations.

Restoration is independent of the current compression checkbox setting.

### Restore Procedure

1. Select the original source directory.
2. Select the removed-files directory containing the backup.
3. Select a valid log file.
4. Click **Restore**.
5. Select the required backup type.
6. Select the manifest, ZIP archive or legacy backup folder.
7. Review the restoration preview.
8. Confirm the operation.
9. Review the completed processing log.

The original source directory must exist.

Missing subdirectories are recreated during restoration.

### Backup Selection

The Restore button displays the following choices:

| Option | Description |
|---|---|
| Yes | Select a restore manifest or ZIP archive. |
| No | Select a legacy uncompressed backup folder. |
| Cancel | Cancel the restore operation. |

### Restore from a Manifest

Select the JSON restore manifest associated with the required duplicate removal operation.

The manifest identifies the original file paths, stored backup locations and expected SHA-256 hashes.

The application determines whether each file must be copied from an uncompressed backup or extracted from a ZIP archive.

This is the preferred restoration method.

### Restore from a ZIP Archive

Select the ZIP archive containing the removed duplicate files.

If an associated restore manifest exists, the application uses it to recover the original filenames and locations.

If no associated manifest exists, the application reconstructs the restore paths using the relative directory structure stored inside the archive.

### Restore from an Uncompressed Backup

For backups containing a restore manifest, select the relevant manifest.

The application copies files directly from their stored locations into their original directories.

For older backups without manifests, select the legacy uncompressed backup folder option.

Whole-folder restoration is unavailable when restore manifests exist in the removed-files directory. Select the relevant manifest instead.

### Restore Preview

Before restoring files, the application examines the original file locations and available backup contents.

| Status | Description |
|---|---|
| Ready | The backup file is available and the original destination is unoccupied. |
| Identical | An existing file has the expected SHA-256 hash. |
| Conflict | A different file or directory occupies the original destination. |
| Missing | The required backup file or archive entry is unavailable. |

The proposed restoration is displayed in the activity log.

A summary is presented before confirmation.

### Restoration and Verification

During restoration, the application:

1. Validates the original and stored file paths.
2. Checks whether the original file already exists.
3. Creates missing parent directories.
4. Copies or extracts the file into a temporary file.
5. Verifies its SHA-256 hash.
6. Moves the verified temporary file into its original location.
7. Records the restoration result.

Existing files are not overwritten.

Identical existing files are skipped.

Conflicting files are reported and left unchanged.

Backup files, ZIP archives and restore manifests remain available after restoration.

### Legacy Backups

Backups created before restore manifests were introduced can be restored using their stored relative directory structures.

Original filenames cannot always be recovered automatically if collision handling renamed the backup files.

ZIP files located directly in the removed-files root directory are excluded from legacy folder restoration and can be restored separately.

## Configuration

The application uses four JSON configuration files.

| File | Purpose |
|---|---|
| `PowerShellDuplicateRemovalTool.json` | Current application settings and directory preferences. |
| `PowerShellDuplicateRemovalTool-Template.json` | Template for creating a new personal settings file. |
| `FormLayout.json` | Main application window layout and appearance. |
| `ReviewFormLayout.json` | Duplicate review window layout and appearance. |

### Personal Settings

The application loads its personal settings from:

```text
config/PowerShellDuplicateRemovalTool.json
```

Settings can be edited directly or through the graphical interface.

Find duplicates and Run automatically save the current settings after directory and log validation.

The Save settings button saves preferences without scanning or moving files.

### Example Configuration

```json
{
    "duplicate_keys": {
        "archive_name": "RemovedDuplicates",
        "log_file": "C:/Users/User/Logs/DuplicateRemoval.log",
        "source_directory": "C:/Users/User/Pictures",
        "compress_removed_files": true,
        "removed_files_directory": "C:/Users/User/RemovedDuplicates",
        "remove_latest_creation_date": true
    }
}
```

Replace the example paths with appropriate locations on your computer.

### Configuration Template

The supplied configuration template contains empty directory and filename settings.

```json
{
    "duplicate_keys": {
        "archive_name": "",
        "log_file": "",
        "source_directory": "",
        "compress_removed_files": true,
        "removed_files_directory": "",
        "remove_latest_creation_date": true
    }
}
```

Use this template when creating a new personal configuration.

The application currently requires the personal configuration file to exist before startup.

### Configuration Keys

| Key | Description |
|---|---|
| `archive_name` | Filename used when creating a ZIP archive. Required when compression is enabled. |
| `log_file` | Absolute path to the activity log. |
| `source_directory` | Directory scanned for duplicates and used as the restoration destination. |
| `compress_removed_files` | Enables ZIP compression, verification and cleanup when `true`. |
| `removed_files_directory` | Directory containing removed files, archives and restore manifests. |
| `remove_latest_creation_date` | Prefers the oldest-created file when `true` and the newest-created file when `false`. |

Forward slashes can be used in JSON filesystem paths.

Backslashes must be escaped according to JSON syntax.

Directory and log paths support environment variable expansion.

## Graphical Interface Configuration

The graphical interface is defined separately from the application logic.

### Main Window

```text
config/FormLayout.json
```

Defines the main application window, including:

- Source directory controls.
- Removed-files directory controls.
- Log file controls.
- Retention options.
- Compression options.
- Archive name.
- Application buttons.
- Activity log.
- Progress bar.
- Status label.

### Review Window

```text
config/ReviewFormLayout.json
```

Defines the duplicate review window, including:

- Duplicate statistics.
- Category checkboxes.
- Category counts.
- Bulk selection buttons.
- Duplicate details list.
- List column proportions.
- Movement and cancellation controls.

### Dynamic Layout

Control positions and dimensions are calculated using percentages of the available form client area.

Controls are repositioned and resized when the application window is resized.

Review list column widths are also recalculated dynamically.

### Example Control Definition

```json
{
    "name": "BrowseSource",
    "type": "Button",
    "text": "Browse...",
    "x_percent": 84,
    "y_percent": 6,
    "width_percent": 14,
    "height_percent": 4.5
}
```

### Example Form Definition

```json
{
    "title": "Remove Duplicates",
    "width": 790,
    "height": 664,
    "font": "Segoe UI",
    "font_size": 10,
    "properties": {
        "StartPosition": "CenterScreen",
        "FormBorderStyle": "Sizable",
        "MaximizeBox": true,
        "BackColor": "#F0F0F0",
        "ForeColor": "#202020"
    }
}
```

The graphical interface can be modified without changing the PowerShell form creation functions.

Control names must remain consistent with the application's event bindings.

## Activity Logging

The application writes timestamped processing information to the selected log file while displaying activity in the graphical interface.

The log records:

- Processing start and completion.
- Source and removed-files directories.
- Selected processing settings.
- Total files discovered.
- Duplicate candidates and retained file paths.
- Original and destination paths for moved files.
- Archive verification.
- Empty-directory cleanup.
- Restoration previews.
- Restored files.
- Identical existing files.
- Restoration conflicts.
- Missing backup files.
- Skipped files and directories.
- Errors.

Existing log files are appended to rather than overwritten.

The log file is required for scanning, removal and restoration operations.

If the log file cannot be opened, processing stops before any source files are moved or restored.

## Application Architecture

The application follows a modular, configuration-driven architecture.

Application constants are defined at the top of the main PowerShell script.

The Main function initializes the application, imports modules, loads configuration, creates the graphical interface and registers event handlers.

Application state is maintained through the form context.

Reusable functions receive the values required for their operations through parameters.

Graphical interface configuration is separated from processing logic.

### Module Responsibilities

| Module | Responsibility |
|---|---|
| `PowerShellDuplicateRemovalTool.ps1` | Application constants, initialization, event handling, processing workflows and main entry point. |
| `ArchiveUtils.psm1` | ZIP archive creation, archive verification, entry discovery and individual file extraction. |
| `ConfigUtils.psm1` | JSON configuration loading and saving. |
| `DuplicateUtils.psm1` | Duplicate grouping, classification, retention selection, movement planning and file movement. |
| `FileUtils.psm1` | Path validation, file discovery, SHA-256 hashing, binary comparison and empty-directory cleanup. |
| `FormUtils.psm1` | Windows Forms creation, control properties, dynamic layout, browsing dialogs, confirmation and progress updates. |
| `LoggingUtils.psm1` | Log file validation, initialization, formatting and writing. |
| `RestoreUtils.psm1` | Restore path validation, manifest management, conflict detection, verified file copying and restore statistics. |
| `ReviewUtils.psm1` | Duplicate review categories, selection management, statistics, list item construction and column sizing. |

### Application Workflow

```mermaid
flowchart TD
    A[Batch Launcher] --> B[Main]
    B --> C[Initialize Assemblies and Modules]
    C --> D[Load JSON Configuration]
    D --> E[Create Graphical Interface]
    E --> F{Select Action}

    F -->|Find duplicates| G[Validate Directories and Log]
    F -->|Run| G
    F -->|Restore| S[Validate Directories and Log]
    F -->|Save settings| T[Save Configuration]
    F -->|Close| U[Close Application]

    G --> H[Discover Files]
    H --> I[Group by File Size]
    I --> J[Calculate SHA-256 Hashes]
    J --> K[Compare Binary Contents]
    K --> L{Duplicates Found?}

    L -->|No| O[Complete]
    L -->|Yes| M[Display Duplicate Review]
    M --> N{Move Selected Files?}

    N -->|No| O
    N -->|Yes| P{Confirm Movement?}

    P -->|No| O
    P -->|Yes| Q[Record Restore Mapping]
    Q --> R[Move Verified Duplicate Files]
    R --> V[Cleanup Affected Source Directories]
    V --> W{Compression Enabled?}

    W -->|No| O
    W -->|Yes| X[Create ZIP Archive]
    X --> Y[Verify Archive]
    Y --> Z[Update Restore Manifest]
    Z --> AA[Remove Verified Uncompressed Backups]
    AA --> AB[Cleanup Affected Destination Directories]
    AB --> O

    S --> AC[Select Backup]
    AC --> AD[Construct Restore Plan]
    AD --> AE[Check Backup Contents and Existing Files]
    AE --> AF{Confirm Restoration?}

    AF -->|No| O
    AF -->|Yes| AG[Restore and Verify Files]
    AG --> AH[Record Restore Results]
    AH --> O

    O --> F
    T --> F
```

## OneDrive and Cloud Storage

The application can identify duplicate files within locally synchronized cloud storage directories.

When using OneDrive:

1. Select **Always keep on this device** to download the required files locally.
2. Allow synchronization and downloading to complete.
3. Pause synchronization before processing.
4. Select a removed-files directory outside OneDrive.
5. Select a log file outside the processing directories.
6. Run Find duplicates and review the results.
7. Run the duplicate removal operation.
8. Review the remaining and removed files.
9. Resume synchronization.

Files identified as online-only by their Offline attribute cause processing to stop.

Moving files outside a synchronized directory will result in their removal from the corresponding cloud location when synchronization resumes.

Restoring files into a synchronized directory may cause the restored files to be uploaded.

Restoration and directory cleanup may reject cloud-backed paths that have filesystem reparse-point attributes.

## Repeat Processing

The application can be run repeatedly against the same source directory.

Subsequent scans identify duplicates that remain, including intentionally retained duplicates and newly introduced duplicate files.

When no duplicates are found, file movement and compression are skipped.

Each duplicate removal operation involving file movement generates its own restore manifest.

Existing backup files and archives are not overwritten.

Restoring the same backup again skips identical existing files.

## Safety and Limitations

- Keep an independent backup of important files, just in case.
- Review cross-directory duplicates before selecting them for removal, as identical files may be required in multiple locations.
- Entire drive roots and network share roots are not accepted as processing directories.
- Source and removed-files directories must not overlap.
- `.git` directories and recognized filesystem links are skipped during discovery.
- Linked paths and unsafe archive entry paths are rejected where applicable.
- Files should not be modified while processing is underway.
- Completed file movements are not automatically rolled back if an operation is interrupted.
- Restore manifests are associated with their original directory paths.
- Restoration verifies file contents but is not intended to reproduce every original filesystem attribute or permission.
- Review the activity log if an operation encounters an error.

## Contributing

Bug reports, feature requests and improvements are welcome through GitHub Issues and pull requests.

## Licence

This project is released under the MIT License.

See the [LICENSE](LICENSE) file for details.
