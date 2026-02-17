module app;

import std.conv : to;
import std.random : Random, uniform, unpredictableSeed;
import std.string : format;

import gtk.Main;
import gtk.MainWindow;
import gtk.Box;
import gtk.Grid;
import gtk.Button;
import gtk.Entry;
import gtk.EditableIF;
import gtk.Label;
import gtk.ToggleButton;
import gtk.Separator;
import gtk.Widget;
import gtkc.gtktypes;

alias Board = int[9][9];
alias FixedCells = bool[9][9];

enum Difficulty {
    easy,
    medium,
    hard
}

struct SudokuGame {
    Board puzzle;
    Board solution;
    Board current;
    FixedCells fixedCells;

    bool isComplete() const {
        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                if (current[r][c] != solution[r][c]) {
                    return false;
                }
            }
        }
        return true;
    }

    bool isCorrectAt(int row, int col) const {
        if (current[row][col] == 0) {
            return true;
        }
        return current[row][col] == solution[row][col];
    }
}

class SudokuEngine {
private:
    Random rng;

public:
    this() {
        rng = Random(unpredictableSeed);
    }

    SudokuGame generate(Difficulty difficulty) {
        SudokuGame game;

        Board empty;
        fillBoard(empty);
        game.solution = empty;
        game.puzzle = empty;

        immutable targetRemovals = difficultyToRemovals(difficulty);
        carvePuzzle(game.puzzle, targetRemovals);

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                game.current[r][c] = game.puzzle[r][c];
                game.fixedCells[r][c] = game.puzzle[r][c] != 0;
            }
        }

        return game;
    }

private:
    int difficultyToRemovals(Difficulty difficulty) {
        final switch (difficulty) {
            case Difficulty.easy: return 38;
            case Difficulty.medium: return 46;
            case Difficulty.hard: return 53;
        }
    }

    void fillBoard(ref Board board) {
        solveBacktracking(board);
    }

    bool solveBacktracking(ref Board board) {
        int row;
        int col;
        if (!findEmptyCell(board, row, col)) {
            return true;
        }

        auto candidates = shuffledDigits();
        foreach (candidate; candidates) {
            if (isValidMove(board, row, col, candidate)) {
                board[row][col] = candidate;
                if (solveBacktracking(board)) {
                    return true;
                }
                board[row][col] = 0;
            }
        }

        return false;
    }

    int[] shuffledDigits() {
        int[] values = [1, 2, 3, 4, 5, 6, 7, 8, 9];
        foreach (i; 0 .. values.length) {
            immutable j = uniform(i, values.length, rng);
            auto tmp = values[i];
            values[i] = values[j];
            values[j] = tmp;
        }
        return values;
    }

    bool findEmptyCell(const ref Board board, out int row, out int col) {
        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                if (board[r][c] == 0) {
                    row = r;
                    col = c;
                    return true;
                }
            }
        }

        row = -1;
        col = -1;
        return false;
    }

    bool isValidMove(const ref Board board, int row, int col, int value) {
        foreach (i; 0 .. 9) {
            if (board[row][i] == value || board[i][col] == value) {
                return false;
            }
        }

        immutable boxRow = (row / 3) * 3;
        immutable boxCol = (col / 3) * 3;

        foreach (r; boxRow .. boxRow + 3) {
            foreach (c; boxCol .. boxCol + 3) {
                if (board[r][c] == value) {
                    return false;
                }
            }
        }

        return true;
    }

    void carvePuzzle(ref Board board, int targetRemovals) {
        int removed = 0;
        int attempts = 0;

        while (removed < targetRemovals && attempts < 5000) {
            attempts++;
            immutable row = uniform(0, 9, rng);
            immutable col = uniform(0, 9, rng);

            if (board[row][col] == 0) {
                continue;
            }

            immutable backup = board[row][col];
            board[row][col] = 0;

            auto clone = board;
            immutable count = countSolutions(clone, 2);
            if (count != 1) {
                board[row][col] = backup;
            } else {
                removed++;
            }
        }
    }

    int countSolutions(ref Board board, int limit) {
        int row;
        int col;

        if (!findEmptyCell(board, row, col)) {
            return 1;
        }

        int total = 0;
        foreach (value; 1 .. 10) {
            if (!isValidMove(board, row, col, value)) {
                continue;
            }

            board[row][col] = value;
            total += countSolutions(board, limit);
            board[row][col] = 0;

            if (total >= limit) {
                return total;
            }
        }

        return total;
    }
}

class SudokuWindow {
private:
    MainWindow window;
    Grid boardGrid;
    Label statusLabel;
    ToggleButton notesToggle;

    Entry[9][9] cellEntries;
    string[9][9] notes;

    SudokuEngine engine;
    SudokuGame game;

    bool suppressEvents = false;
    Difficulty currentDifficulty = Difficulty.medium;
    Random uiRng;

public:
    this() {
        engine = new SudokuEngine();
        uiRng = Random(unpredictableSeed);

        window = new MainWindow("Sudoku (D + GTK-D)");
        window.setDefaultSize(620, 760);
        window.setBorderWidth(12);
        window.addOnDestroy((Widget _) { Main.quit(); });

        auto root = new Box(GtkOrientation.VERTICAL, 8);
        window.add(root);

        auto controls = buildControls();
        root.packStart(controls, false, false, 0);

        root.packStart(new Separator(GtkOrientation.HORIZONTAL), false, false, 0);

        boardGrid = new Grid();
        boardGrid.setRowSpacing(4);
        boardGrid.setColumnSpacing(4);
        boardGrid.setHalign(GtkAlign.CENTER);
        boardGrid.setValign(GtkAlign.CENTER);

        buildBoardGrid();
        root.packStart(boardGrid, true, true, 6);

        statusLabel = new Label("Ready. Start a new puzzle.");
        statusLabel.setXalign(0f);
        root.packStart(statusLabel, false, false, 0);

        startNewGame(currentDifficulty);
    }

    void showAll() {
        window.showAll();
    }

private:
    Box buildControls() {
        auto controls = new Box(GtkOrientation.VERTICAL, 8);

        auto difficultyRow = new Box(GtkOrientation.HORIZONTAL, 6);
        auto easyButton = new Button("New Easy");
        auto mediumButton = new Button("New Medium");
        auto hardButton = new Button("New Hard");

        easyButton.addOnClicked((Button _) { startNewGame(Difficulty.easy); });
        mediumButton.addOnClicked((Button _) { startNewGame(Difficulty.medium); });
        hardButton.addOnClicked((Button _) { startNewGame(Difficulty.hard); });

        difficultyRow.packStart(easyButton, false, false, 0);
        difficultyRow.packStart(mediumButton, false, false, 0);
        difficultyRow.packStart(hardButton, false, false, 0);

        auto actionRow = new Box(GtkOrientation.HORIZONTAL, 6);
        auto checkButton = new Button("Check");
        auto hintButton = new Button("Hint");
        auto clearButton = new Button("Clear Non-fixed");
        auto solveButton = new Button("Solve");
        notesToggle = new ToggleButton("Notes");

        checkButton.addOnClicked(&onCheckClicked);
        hintButton.addOnClicked(&onHintClicked);
        clearButton.addOnClicked(&onClearClicked);
        solveButton.addOnClicked(&onSolveClicked);
        notesToggle.addOnToggled(&onNotesToggled);

        actionRow.packStart(checkButton, false, false, 0);
        actionRow.packStart(hintButton, false, false, 0);
        actionRow.packStart(clearButton, false, false, 0);
        actionRow.packStart(solveButton, false, false, 0);
        actionRow.packStart(notesToggle, false, false, 0);

        controls.packStart(difficultyRow, false, false, 0);
        controls.packStart(actionRow, false, false, 0);

        return controls;
    }

    void buildBoardGrid() {
        foreach (row; 0 .. 9) {
            foreach (col; 0 .. 9) {
                auto entry = new Entry();
                entry.setMaxLength(1);
                entry.setWidthChars(2);
                entry.setAlignment(0.5f);
                entry.setHalign(GtkAlign.FILL);
                entry.setValign(GtkAlign.FILL);

                immutable r = row;
                immutable c = col;
                entry.addOnChanged((EditableIF _) { onCellChanged(r, c); });

                cellEntries[row][col] = entry;
                boardGrid.attach(entry, col, row, 1, 1);
            }
        }
    }

    void startNewGame(Difficulty difficulty) {
        currentDifficulty = difficulty;
        game = engine.generate(difficulty);

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                notes[r][c] = "";
            }
        }

        refreshBoardFromState();

        final switch (difficulty) {
            case Difficulty.easy: statusLabel.setText("Easy puzzle generated."); break;
            case Difficulty.medium: statusLabel.setText("Medium puzzle generated."); break;
            case Difficulty.hard: statusLabel.setText("Hard puzzle generated."); break;
        }
    }

    void refreshBoardFromState() {
        suppressEvents = true;
        scope(exit) suppressEvents = false;

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                auto entry = cellEntries[r][c];
                immutable value = game.current[r][c];
                immutable isFixed = game.fixedCells[r][c];

                if (value == 0) {
                    entry.setText(notes[r][c]);
                } else {
                    entry.setText(to!string(value));
                }

                entry.setEditable(!isFixed);
                entry.setCanFocus(!isFixed);
                entry.setSensitive(true);
                entry.setTooltipText("");
            }
        }

        refreshConflicts();
    }

    void onCellChanged(int row, int col) {
        if (suppressEvents || game.fixedCells[row][col]) {
            return;
        }

        auto entry = cellEntries[row][col];
        auto text = entry.getText();

        if (notesToggle.getActive()) {
            auto filtered = filterNotesText(text);
            if (filtered != text) {
                suppressEvents = true;
                entry.setText(filtered);
                suppressEvents = false;
            }
            notes[row][col] = filtered;
            game.current[row][col] = 0;
            refreshConflicts();
            statusLabel.setText("Notes mode: enter candidate digits (1-9).");
            return;
        }

        notes[row][col] = "";
        auto digit = parseSingleDigit(text);

        suppressEvents = true;
        if (digit == 0) {
            entry.setText("");
            game.current[row][col] = 0;
        } else {
            entry.setText(to!string(digit));
            game.current[row][col] = digit;
        }
        suppressEvents = false;

        refreshConflicts();

        if (game.isComplete()) {
            statusLabel.setText("Solved! Great job.");
        } else {
            statusLabel.setText("Keep going...");
        }
    }

    void refreshConflicts() {
        int conflictCount = 0;

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                auto entry = cellEntries[r][c];
                auto value = game.current[r][c];

                if (value == 0) {
                    entry.setTooltipText("");
                    continue;
                }

                if (isConflicting(r, c, value) || !game.isCorrectAt(r, c)) {
                    conflictCount++;
                    entry.setTooltipText("Conflict or incorrect value");
                } else {
                    entry.setTooltipText("");
                }
            }
        }

        if (conflictCount > 0) {
            statusLabel.setText(format("%s conflicting/incorrect cell(s).", conflictCount));
        }
    }

    bool isConflicting(int row, int col, int value) {
        foreach (i; 0 .. 9) {
            if (i != col && game.current[row][i] == value) {
                return true;
            }
            if (i != row && game.current[i][col] == value) {
                return true;
            }
        }

        immutable boxRow = (row / 3) * 3;
        immutable boxCol = (col / 3) * 3;

        foreach (r; boxRow .. boxRow + 3) {
            foreach (c; boxCol .. boxCol + 3) {
                if ((r != row || c != col) && game.current[r][c] == value) {
                    return true;
                }
            }
        }

        return false;
    }

    void onCheckClicked(Button _) {
        int wrong = 0;
        int empty = 0;

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                immutable value = game.current[r][c];
                if (value == 0) {
                    empty++;
                    continue;
                }
                if (value != game.solution[r][c]) {
                    wrong++;
                }
            }
        }

        if (wrong == 0 && empty == 0) {
            statusLabel.setText("Puzzle solved correctly.");
        } else {
            statusLabel.setText(format("Check: %s wrong, %s empty.", wrong, empty));
        }
    }

    void onHintClicked(Button _) {
        int[][] empties;

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                if (!game.fixedCells[r][c] && game.current[r][c] == 0) {
                    empties ~= [r, c];
                }
            }
        }

        if (empties.length == 0) {
            statusLabel.setText("No empty editable cells for a hint.");
            return;
        }

        immutable idx = uniform(0, empties.length, uiRng);
        immutable row = empties[idx][0];
        immutable col = empties[idx][1];

        game.current[row][col] = game.solution[row][col];
        notes[row][col] = "";

        refreshBoardFromState();
        statusLabel.setText(format("Hint placed at row %s, col %s.", row + 1, col + 1));

        if (game.isComplete()) {
            statusLabel.setText("Solved! Great job.");
        }
    }

    void onClearClicked(Button _) {
        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                if (!game.fixedCells[r][c]) {
                    game.current[r][c] = 0;
                    notes[r][c] = "";
                }
            }
        }

        refreshBoardFromState();
        statusLabel.setText("Cleared all non-fixed cells.");
    }

    void onSolveClicked(Button _) {
        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                game.current[r][c] = game.solution[r][c];
                notes[r][c] = "";
            }
        }

        refreshBoardFromState();
        statusLabel.setText("Solution revealed.");
    }

    void onNotesToggled(ToggleButton _) {
        immutable active = notesToggle.getActive();

        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                auto entry = cellEntries[r][c];
                entry.setMaxLength(active ? 9 : 1);
            }
        }

        if (active) {
            statusLabel.setText("Notes mode enabled.");
        } else {
            statusLabel.setText("Notes mode disabled.");
            normalizeBoardAfterNotes();
        }
    }

    void normalizeBoardAfterNotes() {
        foreach (r; 0 .. 9) {
            foreach (c; 0 .. 9) {
                if (game.fixedCells[r][c]) {
                    continue;
                }

                auto entry = cellEntries[r][c];
                auto digit = parseSingleDigit(entry.getText());
                if (digit == 0) {
                    game.current[r][c] = 0;
                    notes[r][c] = "";
                } else {
                    game.current[r][c] = digit;
                    notes[r][c] = "";
                }
            }
        }

        refreshBoardFromState();
    }

    string filterNotesText(string value) {
        bool[10] seen;
        string outText;

        foreach (ch; value) {
            if (ch < '1' || ch > '9') {
                continue;
            }

            immutable digit = cast(int)(ch - '0');
            if (!seen[digit]) {
                seen[digit] = true;
                outText ~= ch;
            }
        }

        return outText;
    }

    int parseSingleDigit(string value) {
        foreach_reverse (ch; value) {
            if (ch >= '1' && ch <= '9') {
                return cast(int)(ch - '0');
            }
        }
        return 0;
    }
}

void main(string[] args) {
    Main.init(args);
    auto sudoku = new SudokuWindow();
    sudoku.showAll();
    Main.run();
}
