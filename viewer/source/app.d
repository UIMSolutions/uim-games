module app;

import std.array : join;
import std.conv : to;
import std.exception : enforce;
import std.file : exists, getSize, readText, remove, rename;
import std.path : absolutePath, baseName, buildPath, dirName, extension;
import std.process : execute;
import std.string : chomp, format, split, splitLines, startsWith, strip, toStringz;
import std.utf : UTFException;
import std.uni : toLower;

import core.stdc.string : strlen;
import core.stdc.time : ctime, time_t;
import core.sys.posix.sys.stat : S_IWUSR, chmod, stat, stat_t;
import gdk.Pixbuf;

import gtk.Box;
import gtk.Button;
import gtk.CheckButton;
import gtk.Entry;
import gtk.FileChooserDialog;
import gtk.FileFilter;
import gtk.Image;
import gtk.Label;
import gtk.Main;
import gtk.MainWindow;
import gtk.MessageDialog;
import gtk.ScrolledWindow;
import gtk.TextBuffer;
import gtk.TextView;
import gtk.Widget;
import gtk.c.types;

class DocumentViewerWindow {
private:
    enum ImageFitMode {
        WIDTH,
        HEIGHT
    }

    MainWindow window;
    Label fileLabel;
    Label statusLabel;
    Button filePrevButton;
    Button fileNextButton;
    Label fileIndexLabel;
    Button fitWidthButton;
    Button fitHeightButton;
    Button pdfPrevButton;
    Button pdfNextButton;
    Label pdfPageLabel;
    Entry fileNameEntry;
    CheckButton readOnlyCheck;
    Label propertyTypeLabel;
    Label propertySizeLabel;
    Label propertyModifiedLabel;
    Label propertyPathLabel;
    TextView textView;
    Image imageView;
    ScrolledWindow textContainer;
    ScrolledWindow imageContainer;
    Pixbuf sourceImagePixbuf;
    ImageFitMode imageFitMode = ImageFitMode.WIDTH;
    string currentFilePath;
    string[] openedFiles;
    int currentFileIndex = -1;
    int currentPdfPage;
    int totalPdfPages;
    string pdfPreviewPath;

public:
    this() {
        window = new MainWindow("Document Viewer (D + GTK-D)");
        window.setDefaultSize(960, 640);
        window.setBorderWidth(10);
        window.addOnDestroy((Widget _) { Main.quit(); });

        auto root = new Box(GtkOrientation.VERTICAL, 8);
        window.add(root);

        auto openButton = new Button("Open Document");
        openButton.addOnClicked((Button _) { onOpenClicked(); });
        root.packStart(openButton, false, false, 0);

        auto fileNavRow = new Box(GtkOrientation.HORIZONTAL, 6);
        root.packStart(fileNavRow, false, false, 0);

        filePrevButton = new Button("Previous File");
        filePrevButton.setSensitive(false);
        filePrevButton.addOnClicked((Button _) { onPreviousFileClicked(); });
        fileNavRow.packStart(filePrevButton, false, false, 0);

        fileNextButton = new Button("Next File");
        fileNextButton.setSensitive(false);
        fileNextButton.addOnClicked((Button _) { onNextFileClicked(); });
        fileNavRow.packStart(fileNextButton, false, false, 0);

        fileIndexLabel = new Label("File: -");
        fileIndexLabel.setXalign(0f);
        fileNavRow.packStart(fileIndexLabel, false, false, 0);

        fileLabel = new Label("No file selected");
        fileLabel.setXalign(0f);
        root.packStart(fileLabel, false, false, 0);

        statusLabel = new Label("Ready");
        statusLabel.setXalign(0f);
        root.packStart(statusLabel, false, false, 0);

        auto fitRow = new Box(GtkOrientation.HORIZONTAL, 6);
        root.packStart(fitRow, false, false, 0);

        fitWidthButton = new Button("Fit Width");
        fitWidthButton.setSensitive(false);
        fitWidthButton.addOnClicked((Button _) {
            imageFitMode = ImageFitMode.WIDTH;
            applyImageFit();
        });
        fitRow.packStart(fitWidthButton, false, false, 0);

        fitHeightButton = new Button("Fit Height");
        fitHeightButton.setSensitive(false);
        fitHeightButton.addOnClicked((Button _) {
            imageFitMode = ImageFitMode.HEIGHT;
            applyImageFit();
        });
        fitRow.packStart(fitHeightButton, false, false, 0);

        auto pdfNavRow = new Box(GtkOrientation.HORIZONTAL, 6);
        root.packStart(pdfNavRow, false, false, 0);

        pdfPrevButton = new Button("Previous Page");
        pdfPrevButton.setSensitive(false);
        pdfPrevButton.addOnClicked((Button _) { onPreviousPdfPageClicked(); });
        pdfNavRow.packStart(pdfPrevButton, false, false, 0);

        pdfNextButton = new Button("Next Page");
        pdfNextButton.setSensitive(false);
        pdfNextButton.addOnClicked((Button _) { onNextPdfPageClicked(); });
        pdfNavRow.packStart(pdfNextButton, false, false, 0);

        pdfPageLabel = new Label("PDF page: -");
        pdfPageLabel.setXalign(0f);
        pdfNavRow.packStart(pdfPageLabel, false, false, 0);

        auto propertiesPanel = new Box(GtkOrientation.VERTICAL, 4);
        root.packStart(propertiesPanel, false, false, 0);

        auto nameRow = new Box(GtkOrientation.HORIZONTAL, 6);
        propertiesPanel.packStart(nameRow, false, false, 0);

        auto nameCaption = new Label("Name:");
        nameCaption.setXalign(0f);
        nameRow.packStart(nameCaption, false, false, 0);

        fileNameEntry = new Entry();
        fileNameEntry.setHexpand(true);
        fileNameEntry.setSensitive(false);
        nameRow.packStart(fileNameEntry, true, true, 0);

        auto applyPropertiesButton = new Button("Apply Properties");
        applyPropertiesButton.setSensitive(false);
        applyPropertiesButton.addOnClicked((Button _) { onApplyPropertiesClicked(); });
        nameRow.packStart(applyPropertiesButton, false, false, 0);

        readOnlyCheck = new CheckButton("Read-only (owner cannot write)");
        readOnlyCheck.setSensitive(false);
        propertiesPanel.packStart(readOnlyCheck, false, false, 0);

        propertyTypeLabel = new Label("Type: -");
        propertyTypeLabel.setXalign(0f);
        propertiesPanel.packStart(propertyTypeLabel, false, false, 0);

        propertySizeLabel = new Label("Size: -");
        propertySizeLabel.setXalign(0f);
        propertiesPanel.packStart(propertySizeLabel, false, false, 0);

        propertyModifiedLabel = new Label("Modified: -");
        propertyModifiedLabel.setXalign(0f);
        propertiesPanel.packStart(propertyModifiedLabel, false, false, 0);

        propertyPathLabel = new Label("Path: -");
        propertyPathLabel.setXalign(0f);
        propertiesPanel.packStart(propertyPathLabel, false, false, 0);

        this.applyPropertiesButton = applyPropertiesButton;

        auto scrolled = new ScrolledWindow(null, null);
        scrolled.setHexpand(true);
        scrolled.setVexpand(true);

        textView = new TextView();
        textView.setEditable(false);
        textView.setMonospace(true);
        textView.setWrapMode(WrapMode.WORD_CHAR);

        scrolled.add(textView);
        textContainer = scrolled;
        root.packStart(textContainer, true, true, 0);

        imageContainer = new ScrolledWindow(null, null);
        imageContainer.setHexpand(true);
        imageContainer.setVexpand(true);

        imageView = new Image();
        imageContainer.add(imageView);
        imageContainer.addOnSizeAllocate((allocation, Widget _) {
            applyImageFit();
        });
        imageContainer.hide();

        root.packStart(imageContainer, true, true, 0);
    }

    void showAll() {
        window.showAll();
    }

private:
    ~this() {
        clearPdfPreview();
    }

    Button applyPropertiesButton;

    void onOpenClicked() {
        auto dialog = new FileChooserDialog(
            "Open Document",
            window,
            FileChooserAction.OPEN,
            ["_Cancel", "_Open"],
            [ResponseType.CANCEL, ResponseType.ACCEPT]
        );
        dialog.setSelectMultiple(true);

        auto supportedFilter = new FileFilter();
        supportedFilter.setName("Supported (Text, Markdown, Images, PDF)");
        supportedFilter.addMimeType("text/plain");
        supportedFilter.addMimeType("text/markdown");
        supportedFilter.addPattern("*.txt");
        supportedFilter.addPattern("*.md");
        supportedFilter.addPattern("*.csv");
        supportedFilter.addPattern("*.log");
        supportedFilter.addPattern("*.json");
        supportedFilter.addPattern("*.xml");
        supportedFilter.addPattern("*.yaml");
        supportedFilter.addPattern("*.yml");
        supportedFilter.addPattern("*.jpg");
        supportedFilter.addPattern("*.jpeg");
        supportedFilter.addPattern("*.png");
        supportedFilter.addPattern("*.gif");
        supportedFilter.addPattern("*.pdf");
        dialog.addFilter(supportedFilter);

        auto allFilesFilter = new FileFilter();
        allFilesFilter.setName("All Files");
        allFilesFilter.addPattern("*");
        dialog.addFilter(allFilesFilter);

        auto response = dialog.run();
        if (response == cast(int) ResponseType.ACCEPT) {
            auto selectedFilesList = dialog.getFilenames();
            auto selectedFiles = selectedFilesList.toArray!string();
            openSelectedFiles(selectedFiles);
        }

        dialog.destroy();
    }

    void onPreviousFileClicked() {
        if (openedFiles.length < 2 || currentFileIndex <= 0) {
            return;
        }

        currentFileIndex -= 1;
        updateFileNavigationState();
        loadDocument(openedFiles[currentFileIndex]);
    }

    void onNextFileClicked() {
        if (openedFiles.length < 2 || currentFileIndex >= cast(int) openedFiles.length - 1) {
            return;
        }

        currentFileIndex += 1;
        updateFileNavigationState();
        loadDocument(openedFiles[currentFileIndex]);
    }

    void openSelectedFiles(string[] filePaths) {
        openedFiles.length = 0;
        currentFileIndex = -1;

        foreach (filePath; filePaths) {
            if (filePath.length > 0) {
                openedFiles ~= absolutePath(filePath);
            }
        }

        if (openedFiles.length == 0) {
            updateFileNavigationState();
            return;
        }

        currentFileIndex = 0;
        updateFileNavigationState();
        loadDocument(openedFiles[currentFileIndex]);
    }

    void loadDocument(string filePath) {
        auto buffer = textView.getBuffer();
        clearPdfPreview();

        try {
            enforce(filePath.length > 0, "No file selected");
            enforce(exists(filePath), "File does not exist");

            immutable fileSize = getSize(filePath);
            if (fileSize > 8 * 1024 * 1024) {
                throw new Exception("File is too large to display (> 8 MB)");
            }

            currentFilePath = absolutePath(filePath);
            updateProperties(currentFilePath, fileSize);

            immutable ext = extension(filePath).toLower();

            if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".gif") {
                disablePdfNavigation();
                loadImageDocument(filePath);
                showImageViewer();

                fileLabel.setText(format("File: %s", absolutePath(filePath)));
                statusLabel.setText(format("Loaded image (%s bytes)", fileSize));
                return;
            }

            if (ext == ".pdf") {
                totalPdfPages = getPdfPageCount(filePath);
                currentPdfPage = 1;
                updatePdfNavigationState();
                renderCurrentPdfPage(filePath, fileSize);
                showImageViewer();

                fileLabel.setText(format("File: %s", absolutePath(filePath)));
                return;
            }

            sourceImagePixbuf = null;
            fitWidthButton.setSensitive(false);
            fitHeightButton.setSensitive(false);
            disablePdfNavigation();

            auto content = readText(filePath);
            buffer.setText(content);
            showTextViewer();

            fileLabel.setText(format("File: %s", absolutePath(filePath)));
            if (ext == ".md") {
                statusLabel.setText(format("Loaded Markdown (%s bytes)", fileSize));
            } else {
                statusLabel.setText(format("Loaded %s bytes", fileSize));
            }
        } catch (UTFException) {
            buffer.setText("");
            showTextViewer();
            fileLabel.setText(format("File: %s", absolutePath(filePath)));
            statusLabel.setText("Cannot display this file as UTF text");
            disablePdfNavigation();
        } catch (Exception ex) {
            buffer.setText("");
            showTextViewer();
            fileLabel.setText("No file selected");
            statusLabel.setText(format("Error: %s", ex.msg));
            disablePdfNavigation();
            resetProperties();
        }
    }

    void onPreviousPdfPageClicked() {
        if (currentPdfPage <= 1 || totalPdfPages < 1 || extension(currentFilePath).toLower() != ".pdf") {
            return;
        }

        currentPdfPage -= 1;
        updatePdfNavigationState();
        renderCurrentPdfPage(currentFilePath, getSize(currentFilePath));
    }

    void onNextPdfPageClicked() {
        if (currentPdfPage >= totalPdfPages || totalPdfPages < 1 || extension(currentFilePath).toLower() != ".pdf") {
            return;
        }

        currentPdfPage += 1;
        updatePdfNavigationState();
        renderCurrentPdfPage(currentFilePath, getSize(currentFilePath));
    }

    void onApplyPropertiesClicked() {
        try {
            enforce(currentFilePath.length > 0, "No file selected");
            enforce(exists(currentFilePath), "File does not exist");

            auto desiredName = strip(fileNameEntry.getText());
            enforce(desiredName.length > 0, "File name cannot be empty");

            immutable renameRequested = desiredName != baseName(currentFilePath);
            immutable targetReadOnly = readOnlyCheck.getActive();
            immutable currentReadOnly = isOwnerReadOnly(currentFilePath);
            immutable permissionsChangeRequested = targetReadOnly != currentReadOnly;

            if (!renameRequested && !permissionsChangeRequested) {
                statusLabel.setText("No property changes");
                return;
            }

            if (!confirmApplyProperties(renameRequested, permissionsChangeRequested, desiredName, targetReadOnly)) {
                statusLabel.setText("Property update canceled");
                return;
            }

            auto updatedPath = currentFilePath;
            if (renameRequested) {
                auto newPath = buildPath(dirName(currentFilePath), desiredName);
                enforce(!exists(newPath), "A file with that name already exists");
                rename(currentFilePath, newPath);
                updatedPath = absolutePath(newPath);
            }

            if (permissionsChangeRequested) {
                setOwnerReadOnly(updatedPath, targetReadOnly);
            }

            if (currentFileIndex >= 0 && currentFileIndex < cast(int) openedFiles.length) {
                openedFiles[currentFileIndex] = updatedPath;
                updateFileNavigationState();
            }

            loadDocument(updatedPath);
            statusLabel.setText("Properties updated");
        } catch (Exception ex) {
            statusLabel.setText(format("Error: %s", ex.msg));
        }
    }

    bool confirmApplyProperties(bool renameRequested, bool permissionsChangeRequested, string desiredName, bool targetReadOnly) {
        string[] actions;

        if (renameRequested) {
            actions ~= format("Rename file to '%s'", desiredName);
        }

        if (permissionsChangeRequested) {
            actions ~= targetReadOnly
                ? "Set owner permission to read-only"
                : "Allow owner write permission";
        }

        auto message = "Apply these property changes?\n- " ~ actions.join("\n- ");

        auto dialog = new MessageDialog(
            window,
            DialogFlags.MODAL,
            MessageType.QUESTION,
            ButtonsType.OK_CANCEL,
            message
        );
        dialog.setTitle("Confirm Property Update");

        auto response = dialog.run();
        dialog.destroy();

        return response == cast(int) ResponseType.OK;
    }

    void showTextViewer() {
        imageContainer.hide();
        textContainer.showAll();
    }

    void showImageViewer() {
        textContainer.hide();
        imageContainer.showAll();
        applyImageFit();
    }

    void loadImageDocument(string filePath) {
        imageView.setFromFile(filePath);
        sourceImagePixbuf = imageView.getPixbuf();
        fitWidthButton.setSensitive(true);
        fitHeightButton.setSensitive(true);
        applyImageFit();
    }

    void renderCurrentPdfPage(string pdfPath, ulong fileSize) {
        auto previewPath = renderPdfPreview(pdfPath, currentPdfPage);
        loadImageDocument(previewPath);
        fileLabel.setText(format("File: %s", absolutePath(pdfPath)));
        statusLabel.setText(format("Loaded PDF page %s/%s (%s bytes)", currentPdfPage, totalPdfPages, fileSize));
    }

    void applyImageFit() {
        if (sourceImagePixbuf is null) {
            return;
        }

        immutable sourceWidth = sourceImagePixbuf.getWidth();
        immutable sourceHeight = sourceImagePixbuf.getHeight();
        if (sourceWidth <= 0 || sourceHeight <= 0) {
            return;
        }

        immutable availableWidth = imageContainer.getAllocatedWidth() - 24;
        immutable availableHeight = imageContainer.getAllocatedHeight() - 24;
        if (availableWidth <= 0 || availableHeight <= 0) {
            imageView.setFromPixbuf(sourceImagePixbuf);
            return;
        }

        int targetWidth;
        int targetHeight;

        if (imageFitMode == ImageFitMode.WIDTH) {
            targetWidth = availableWidth;
            targetHeight = cast(int) ((cast(double) sourceHeight * targetWidth) / sourceWidth);
        } else {
            targetHeight = availableHeight;
            targetWidth = cast(int) ((cast(double) sourceWidth * targetHeight) / sourceHeight);
        }

        if (targetWidth < 1) {
            targetWidth = 1;
        }
        if (targetHeight < 1) {
            targetHeight = 1;
        }

        auto scaled = sourceImagePixbuf.scaleSimple(targetWidth, targetHeight, InterpType.BILINEAR);
        if (scaled !is null) {
            imageView.setFromPixbuf(scaled);
        } else {
            imageView.setFromPixbuf(sourceImagePixbuf);
        }
    }

    string renderPdfPreview(string filePath, int pageNumber) {
        auto outputBase = buildPath("/tmp", "viewer-pdf-preview");
        auto result = execute([
            "pdftoppm",
            "-f", pageNumber.to!string,
            "-l", pageNumber.to!string,
            "-singlefile",
            "-png",
            filePath,
            outputBase
        ]);

        if (result.status != 0) {
            throw new Exception("Failed to render PDF preview. Please install pdftoppm (poppler-utils).");
        }

        auto outputFile = outputBase ~ ".png";
        enforce(exists(outputFile), "PDF preview was not generated");
        pdfPreviewPath = outputFile;
        return outputFile;
    }

    void clearPdfPreview() {
        if (pdfPreviewPath.length == 0) {
            return;
        }

        if (exists(pdfPreviewPath)) {
            try {
                remove(pdfPreviewPath);
            } catch (Exception) {
            }
        }

        pdfPreviewPath = "";
    }

    int getPdfPageCount(string filePath) {
        auto result = execute(["pdfinfo", filePath]);
        if (result.status != 0) {
            throw new Exception("Failed to read PDF metadata. Please install pdfinfo (poppler-utils).");
        }

        foreach (line; result.output.splitLines()) {
            auto trimmedLine = line.strip();
            if (trimmedLine.startsWith("Pages:")) {
                auto pagesPart = trimmedLine["Pages:".length .. $].strip();
                auto tokens = pagesPart.split();
                enforce(tokens.length > 0, "Invalid PDF page information");
                auto pageCount = tokens[0].to!int;
                enforce(pageCount > 0, "PDF has no pages");
                return pageCount;
            }
        }

        throw new Exception("Could not determine PDF page count");
    }

    void disablePdfNavigation() {
        currentPdfPage = 0;
        totalPdfPages = 0;
        pdfPrevButton.setSensitive(false);
        pdfNextButton.setSensitive(false);
        pdfPageLabel.setText("PDF page: -");
    }

    void updatePdfNavigationState() {
        if (totalPdfPages < 1 || currentPdfPage < 1) {
            disablePdfNavigation();
            return;
        }

        pdfPrevButton.setSensitive(currentPdfPage > 1);
        pdfNextButton.setSensitive(currentPdfPage < totalPdfPages);
        pdfPageLabel.setText(format("PDF page: %s / %s", currentPdfPage, totalPdfPages));
    }

    void updateFileNavigationState() {
        if (openedFiles.length == 0 || currentFileIndex < 0) {
            filePrevButton.setSensitive(false);
            fileNextButton.setSensitive(false);
            fileIndexLabel.setText("File: -");
            return;
        }

        filePrevButton.setSensitive(currentFileIndex > 0);
        fileNextButton.setSensitive(currentFileIndex < cast(int) openedFiles.length - 1);
        fileIndexLabel.setText(format("File: %s / %s", currentFileIndex + 1, openedFiles.length));
    }

    void updateProperties(string filePath, ulong fileSize) {
        fileNameEntry.setText(baseName(filePath));
        fileNameEntry.setSensitive(true);
        applyPropertiesButton.setSensitive(true);
        readOnlyCheck.setSensitive(true);

        immutable ext = extension(filePath).toLower();
        auto typeName = "Text";
        if (ext == ".pdf") {
            typeName = "PDF";
        } else if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".gif") {
            typeName = "Image";
        } else if (ext == ".md") {
            typeName = "Markdown";
        }

        propertyTypeLabel.setText(format("Type: %s", typeName));
        propertySizeLabel.setText(format("Size: %s bytes", fileSize));
        propertyModifiedLabel.setText(format("Modified: %s", getModifiedTimeText(filePath)));
        propertyPathLabel.setText(format("Path: %s", filePath));
        readOnlyCheck.setActive(isOwnerReadOnly(filePath));
    }

    void resetProperties() {
        currentFilePath = "";
        fileNameEntry.setText("");
        fileNameEntry.setSensitive(false);
        applyPropertiesButton.setSensitive(false);
        readOnlyCheck.setSensitive(false);
        readOnlyCheck.setActive(false);
        propertyTypeLabel.setText("Type: -");
        propertySizeLabel.setText("Size: -");
        propertyModifiedLabel.setText("Modified: -");
        propertyPathLabel.setText("Path: -");
    }

    bool isOwnerReadOnly(string filePath) {
        stat_t info;
        if (stat(filePath.toStringz(), &info) != 0) {
            throw new Exception("Cannot read file permissions");
        }

        return (info.st_mode & S_IWUSR) == 0;
    }

    void setOwnerReadOnly(string filePath, bool readOnly) {
        stat_t info;
        if (stat(filePath.toStringz(), &info) != 0) {
            throw new Exception("Cannot read file permissions");
        }

        uint updatedMode = cast(uint) info.st_mode;
        if (readOnly) {
            updatedMode &= ~S_IWUSR;
        } else {
            updatedMode |= S_IWUSR;
        }

        if (chmod(filePath.toStringz(), updatedMode) != 0) {
            throw new Exception("Cannot update file permissions");
        }
    }

    string getModifiedTimeText(string filePath) {
        stat_t info;
        if (stat(filePath.toStringz(), &info) != 0) {
            return "Unknown";
        }

        time_t modifiedAt = cast(time_t) info.st_mtime;
        auto raw = ctime(&modifiedAt);
        if (raw is null) {
            return "Unknown";
        }

        return chomp(raw[0 .. strlen(raw)].idup);
    }
}

void main(string[] args) {
    Main.init(args);

    auto app = new DocumentViewerWindow();
    app.showAll();

    Main.run();
}
