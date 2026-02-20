# Document Viewer (D + GTK-D)

A simple desktop document viewer built with **D** and **gtk-d**.

## Features

- Open files with a GTK file chooser
- Open multiple selected files at once
- Navigate selected files with Previous/Next controls
- Display text-based documents in a scrollable view
- Display Markdown (`.md`) documents as text
- Display `.jpg` / `.jpeg` images directly
- Display `.png` / `.gif` images directly
- Display first-page preview for `.pdf` files
- Navigate PDF pages with Previous/Next controls
- Resize image/PDF preview to page width or page height
- Show file properties (type, size, modified time, path)
- Edit file properties (rename file, toggle owner read-only)
- Confirm property edits before applying changes
- Show file path and load status
- Basic handling for non-text files

## Requirements

- D compiler (`dmd`, `ldc2`, or `gdc`)
- `dub`
- GTK 3 development libraries

On Debian/Ubuntu:

```bash
sudo apt install libgtk-3-dev poppler-utils
```

## Run

```bash
cd viewer
dub run
```
