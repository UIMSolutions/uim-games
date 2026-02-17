module app;

import core.time : MonoTime;
import core.thread : Thread;

import std.file : exists, mkdirRecurse, tempDir, write;
import std.math : PI, sin;
import std.path : buildPath;
import std.process : execute;
import std.string : format;

import gdk.Event;
import glib.Timeout;
import gtk.Box;
import gtk.Button;
import gtk.Grid;
import gtk.Label;
import gtk.Main;
import gtk.MainWindow;
import gtk.Widget;
import gtkc.gtktypes;

struct NoteDefinition {
    string name;
    double frequency;
    bool isBlack;
    int gridColumn;
}

struct RecordedNote {
    string noteName;
    int offsetMs;
}

class PianoWindow {
private:
    MainWindow window;
    Label statusLabel;
    Label recordingLabel;

    Button startRecordingButton;
    Button stopRecordingButton;
    Button playRecordingButton;
    Button clearRecordingButton;

    bool isRecording;
    bool isPlayingBack;

    MonoTime recordingStart;
    MonoTime playbackStart;
    size_t playbackIndex;

    RecordedNote[] recording;

    double[string] noteFrequencyByName;
    string[string] samplePathByNote;
    Button[string] keyButtonByNote;
    int[string] highlightMsRemaining;

    immutable NoteDefinition[] notes = [
        NoteDefinition("C4", 261.63, false, 0),
        NoteDefinition("C#4", 277.18, true, 1),
        NoteDefinition("D4", 293.66, false, 2),
        NoteDefinition("D#4", 311.13, true, 3),
        NoteDefinition("E4", 329.63, false, 4),
        NoteDefinition("F4", 349.23, false, 6),
        NoteDefinition("F#4", 369.99, true, 7),
        NoteDefinition("G4", 392.00, false, 8),
        NoteDefinition("G#4", 415.30, true, 9),
        NoteDefinition("A4", 440.00, false, 10),
        NoteDefinition("A#4", 466.16, true, 11),
        NoteDefinition("B4", 493.88, false, 12),
        NoteDefinition("C5", 523.25, false, 14)
    ];

public:
    this() {
        foreach (note; notes) {
            noteFrequencyByName[note.name] = note.frequency;
        }

        window = new MainWindow("Piano Keyboard (D + GTK-D)");
        window.setDefaultSize(980, 440);
        window.setBorderWidth(10);
        window.addOnDestroy((Widget _) { Main.quit(); });
        window.addOnKeyPress(&onKeyPress);

        auto root = new Box(GtkOrientation.VERTICAL, 8);
        window.add(root);

        statusLabel = new Label("Ready");
        statusLabel.setXalign(0f);
        root.packStart(statusLabel, false, false, 0);

        recordingLabel = new Label("Recording: 0 notes");
        recordingLabel.setXalign(0f);
        root.packStart(recordingLabel, false, false, 0);

        auto controls = new Box(GtkOrientation.HORIZONTAL, 6);
        root.packStart(controls, false, false, 0);

        startRecordingButton = new Button("Start Recording");
        startRecordingButton.addOnClicked((Button _) { startRecording(); });
        controls.packStart(startRecordingButton, false, false, 0);

        stopRecordingButton = new Button("Stop Recording");
        stopRecordingButton.addOnClicked((Button _) { stopRecording(); });
        controls.packStart(stopRecordingButton, false, false, 0);

        playRecordingButton = new Button("Play Recording");
        playRecordingButton.addOnClicked((Button _) { playRecording(); });
        controls.packStart(playRecordingButton, false, false, 0);

        clearRecordingButton = new Button("Clear Recording");
        clearRecordingButton.addOnClicked((Button _) { clearRecording(); });
        controls.packStart(clearRecordingButton, false, false, 0);

        auto keyboardGrid = new Grid();
        keyboardGrid.setColumnSpacing(4);
        keyboardGrid.setRowSpacing(4);
        root.packStart(keyboardGrid, true, true, 0);

        foreach (note; notes) {
            auto keyButton = new Button(note.name);
            immutable noteName = note.name;
            keyButton.setCanFocus(false);
            keyButtonByNote[noteName] = keyButton;

            if (note.isBlack) {
                keyButton.setSizeRequest(56, 120);
                keyboardGrid.attach(keyButton, note.gridColumn, 0, 1, 1);
            } else {
                keyButton.setSizeRequest(76, 200);
                keyboardGrid.attach(keyButton, note.gridColumn, 1, 2, 1);
            }

            keyButton.addOnClicked((Button _) { pressNote(noteName); });
        }

        Timeout.add(20, &onHighlightTick, cast(void*) this);

        updateControls();
    }

    void showAll() {
        window.showAll();
    }

private:
    void pressNote(string noteName) {
        playNote(noteName, true);
    }

    void playNote(string noteName, bool shouldRecord) {
        flashKey(noteName);

        if (shouldRecord && isRecording) {
            immutable offsetMs = cast(int) ((MonoTime.currTime - recordingStart).total!"msecs");
            recording ~= RecordedNote(noteName, offsetMs);
            updateRecordingLabel();
        }

        auto frequency = noteFrequencyByName.get(noteName, -1.0);
        if (frequency < 0) {
            statusLabel.setText("Unknown note");
            return;
        }

        ensureSampleExists(noteName, frequency);

        auto pathPtr = noteName in samplePathByNote;
        if (pathPtr is null) {
            statusLabel.setText("Failed to load note sample");
            return;
        }

        immutable samplePath = *pathPtr;
        auto playbackThread = new Thread({
            try {
                execute(["aplay", "-q", samplePath]);
            } catch (Exception) {
            }
        });
        playbackThread.start();

        statusLabel.setText(format("Playing %s", noteName));
    }

    void flashKey(string noteName) {
        auto buttonPtr = noteName in keyButtonByNote;
        if (buttonPtr is null) {
            return;
        }

        auto styleContext = (*buttonPtr).getStyleContext();
        if (styleContext is null) {
            return;
        }

        styleContext.addClass("suggested-action");
        highlightMsRemaining[noteName] = 140;
    }

    static extern(C) int onHighlightTick(void* userData) {
        auto self = cast(PianoWindow) userData;
        return self.updateHighlights() ? 1 : 0;
    }

    bool updateHighlights() {
        string[] expiredNotes;

        foreach (noteName, ref remainingMs; highlightMsRemaining) {
            remainingMs -= 20;
            if (remainingMs <= 0) {
                expiredNotes ~= noteName;
            }
        }

        foreach (noteName; expiredNotes) {
            auto buttonPtr = noteName in keyButtonByNote;
            if (buttonPtr !is null) {
                auto styleContext = (*buttonPtr).getStyleContext();
                if (styleContext !is null) {
                    styleContext.removeClass("suggested-action");
                }
            }

            highlightMsRemaining.remove(noteName);
        }

        return true;
    }

    void ensureSampleExists(string noteName, double frequency) {
        if ((noteName in samplePathByNote) !is null) {
            return;
        }

        auto sampleDirectory = buildPath(tempDir(), "dlang_gtk_piano_samples");
        mkdirRecurse(sampleDirectory);

        auto samplePath = buildPath(sampleDirectory, noteName ~ ".wav");
        if (!exists(samplePath)) {
            write(samplePath, generateWav(frequency));
        }

        samplePathByNote[noteName] = samplePath;
    }

    ubyte[] generateWav(double frequency) {
        enum sampleRate = 44_100;
        enum durationMs = 320;
        enum channels = 1;
        enum bitsPerSample = 16;
        enum bytesPerSample = bitsPerSample / 8;

        immutable sampleCount = sampleRate * durationMs / 1_000;
        immutable dataSize = sampleCount * channels * bytesPerSample;
        immutable riffSize = 36 + dataSize;

        ubyte[] data;
        data.reserve(44 + dataSize);

        void appendString(string s) {
            foreach (ch; s) {
                data ~= cast(ubyte) ch;
            }
        }

        void append16(int value) {
            data ~= cast(ubyte) (value & 0xFF);
            data ~= cast(ubyte) ((value >> 8) & 0xFF);
        }

        void append32(int value) {
            data ~= cast(ubyte) (value & 0xFF);
            data ~= cast(ubyte) ((value >> 8) & 0xFF);
            data ~= cast(ubyte) ((value >> 16) & 0xFF);
            data ~= cast(ubyte) ((value >> 24) & 0xFF);
        }

        appendString("RIFF");
        append32(riffSize);
        appendString("WAVE");

        appendString("fmt ");
        append32(16);
        append16(1);
        append16(channels);
        append32(sampleRate);
        append32(sampleRate * channels * bytesPerSample);
        append16(channels * bytesPerSample);
        append16(bitsPerSample);

        appendString("data");
        append32(dataSize);

        foreach (i; 0 .. sampleCount) {
            immutable t = cast(double) i / sampleRate;
            immutable phase = 2.0 * PI * frequency * t;

            double envelope = 1.0;
            if (i < 320) {
                envelope = cast(double) i / 320.0;
            } else if (i > sampleCount - 700) {
                envelope = cast(double) (sampleCount - i) / 700.0;
            }

            immutable value = 0.35 * envelope * sin(phase);
            immutable pcm = cast(short) (value * 32_767.0);
            append16(pcm);
        }

        return data;
    }

    void startRecording() {
        if (isPlayingBack) {
            statusLabel.setText("Stop playback before recording");
            return;
        }

        recording = [];
        isRecording = true;
        recordingStart = MonoTime.currTime;
        statusLabel.setText("Recording started");
        updateRecordingLabel();
        updateControls();
    }

    void stopRecording() {
        if (!isRecording) {
            statusLabel.setText("Recording is not active");
            return;
        }

        isRecording = false;
        statusLabel.setText(format("Recording stopped (%s notes)", recording.length));
        updateControls();
    }

    void playRecording() {
        if (isRecording) {
            statusLabel.setText("Stop recording before playback");
            return;
        }

        if (isPlayingBack) {
            statusLabel.setText("Playback already running");
            return;
        }

        if (recording.length == 0) {
            statusLabel.setText("No notes recorded");
            return;
        }

        isPlayingBack = true;
        playbackIndex = 0;
        playbackStart = MonoTime.currTime;
        statusLabel.setText("Playback started");
        updateControls();

        Timeout.add(10, &onPlaybackTick, cast(void*) this);
    }

    static extern(C) int onPlaybackTick(void* userData) {
        auto self = cast(PianoWindow) userData;
        return self.stepPlayback() ? 1 : 0;
    }

    bool stepPlayback() {
        immutable elapsedMs = cast(int) ((MonoTime.currTime - playbackStart).total!"msecs");

        while (playbackIndex < recording.length && recording[playbackIndex].offsetMs <= elapsedMs) {
            playNote(recording[playbackIndex].noteName, false);
            playbackIndex++;
        }

        if (playbackIndex >= recording.length) {
            isPlayingBack = false;
            statusLabel.setText(format("Playback finished (%s notes)", recording.length));
            updateControls();
            return false;
        }

        return true;
    }

    void clearRecording() {
        if (isRecording || isPlayingBack) {
            statusLabel.setText("Stop recording/playback first");
            return;
        }

        recording = [];
        updateRecordingLabel();
        statusLabel.setText("Recording cleared");
        updateControls();
    }

    void updateRecordingLabel() {
        recordingLabel.setText(format("Recording: %s notes", recording.length));
    }

    void updateControls() {
        startRecordingButton.setSensitive(!isRecording && !isPlayingBack);
        stopRecordingButton.setSensitive(isRecording);
        playRecordingButton.setSensitive(!isRecording && !isPlayingBack && recording.length > 0);
        clearRecordingButton.setSensitive(!isRecording && !isPlayingBack);
    }

    bool onKeyPress(Event event, Widget _) {
        immutable key = event.key.keyval;

        string noteName;

        switch (key) {
            case cast(uint) 'a':
            case cast(uint) 'A': noteName = "C4"; break;
            case cast(uint) 'w':
            case cast(uint) 'W': noteName = "C#4"; break;
            case cast(uint) 's':
            case cast(uint) 'S': noteName = "D4"; break;
            case cast(uint) 'e':
            case cast(uint) 'E': noteName = "D#4"; break;
            case cast(uint) 'd':
            case cast(uint) 'D': noteName = "E4"; break;
            case cast(uint) 'f':
            case cast(uint) 'F': noteName = "F4"; break;
            case cast(uint) 't':
            case cast(uint) 'T': noteName = "F#4"; break;
            case cast(uint) 'g':
            case cast(uint) 'G': noteName = "G4"; break;
            case cast(uint) 'y':
            case cast(uint) 'Y': noteName = "G#4"; break;
            case cast(uint) 'h':
            case cast(uint) 'H': noteName = "A4"; break;
            case cast(uint) 'u':
            case cast(uint) 'U': noteName = "A#4"; break;
            case cast(uint) 'j':
            case cast(uint) 'J': noteName = "B4"; break;
            case cast(uint) 'k':
            case cast(uint) 'K': noteName = "C5"; break;

            case cast(uint) 'r':
            case cast(uint) 'R': startRecording(); return true;
            case cast(uint) 'x':
            case cast(uint) 'X': stopRecording(); return true;
            case cast(uint) 'p':
            case cast(uint) 'P': playRecording(); return true;
            case cast(uint) 'c':
            case cast(uint) 'C': clearRecording(); return true;
            default:
                return false;
        }

        if (noteName.length > 0) {
            pressNote(noteName);
            return true;
        }

        return false;
    }
}

void main(string[] args) {
    Main.init(args);

    auto app = new PianoWindow();
    app.showAll();

    Main.run();
}
