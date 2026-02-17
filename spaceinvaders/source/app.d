module app;

import std.random : Random, uniform, unpredictableSeed;
import std.string : format;

import cairo.Context;
import gdk.Event;
import glib.Timeout;
import gtk.Main;
import gtk.MainWindow;
import gtk.Box;
import gtk.DrawingArea;
import gtk.Label;
import gtk.Widget;
import gtkc.gdktypes;
import gtkc.gtktypes;

struct Bullet {
    double x;
    double y;
    bool fromPlayer;
}

struct Enemy {
    double x;
    double y;
    bool alive;
}

class SpaceInvadersWindow {
private:
    MainWindow window;
    DrawingArea playfield;
    Label statusLabel;

    Random rng;

    double playerX;
    bool leftPressed;
    bool rightPressed;
    bool firePressed;

    Bullet[] bullets;
    Enemy[] enemies;

    double enemyDirection = 1.0;
    double enemySpeed = 55.0;
    int score;
    int lives;
    int level;

    double shootCooldown;
    double enemyShootCooldown;

    bool gameOver;
    bool gameWon;

    enum double fieldWidth = 800;
    enum double fieldHeight = 600;
    enum double playerWidth = 52;
    enum double playerHeight = 18;
    enum double playerY = fieldHeight - 52;

public:
    this() {
        rng = Random(unpredictableSeed);

        window = new MainWindow("Space Invaders (D + GTK-D)");
        window.setDefaultSize(cast(int) fieldWidth, cast(int) (fieldHeight + 50));
        window.setBorderWidth(8);
        window.addOnDestroy((Widget _) { Main.quit(); });

        auto root = new Box(GtkOrientation.VERTICAL, 6);
        window.add(root);

        statusLabel = new Label("");
        statusLabel.setXalign(0f);
        root.packStart(statusLabel, false, false, 0);

        playfield = new DrawingArea();
        playfield.setSizeRequest(cast(int) fieldWidth, cast(int) fieldHeight);
        playfield.setCanFocus(true);
        playfield.addOnDraw(&onDraw);
        root.packStart(playfield, true, true, 0);

        window.addOnKeyPress(&onKeyPress);
        window.addOnKeyRelease(&onKeyRelease);

        resetGame();
        updateStatus();

        Timeout.add(16, &onTimeoutTick, cast(void*) this);
    }

    void showAll() {
        window.showAll();
        playfield.grabFocus();
    }

private:
    void resetGame() {
        playerX = fieldWidth / 2.0 - playerWidth / 2.0;
        bullets = [];
        score = 0;
        lives = 3;
        level = 1;
        gameOver = false;
        gameWon = false;
        shootCooldown = 0;
        enemyShootCooldown = 0.7;
        enemySpeed = 55;
        createEnemyFormation();
    }

    void createEnemyFormation() {
        enemies = [];
        immutable cols = 10;
        immutable rows = 5;
        immutable startX = 80.0;
        immutable startY = 70.0;
        immutable gapX = 62.0;
        immutable gapY = 42.0;

        foreach (r; 0 .. rows) {
            foreach (c; 0 .. cols) {
                enemies ~= Enemy(startX + c * gapX, startY + r * gapY, true);
            }
        }

        enemyDirection = 1.0;
    }

    static extern(C) int onTimeoutTick(void* userData) {
        auto self = cast(SpaceInvadersWindow) userData;
        return self.onTick() ? 1 : 0;
    }

    bool onTick() {
        immutable dt = 0.016;

        if (!gameOver && !gameWon) {
            updatePlayer(dt);
            updateBullets(dt);
            updateEnemies(dt);
            handleCollisions();
            updateGameState();
        }

        updateStatus();
        playfield.queueDraw();
        return true;
    }

    void updatePlayer(double dt) {
        enum speed = 320.0;

        if (leftPressed && !rightPressed) {
            playerX -= speed * dt;
        } else if (rightPressed && !leftPressed) {
            playerX += speed * dt;
        }

        if (playerX < 0) {
            playerX = 0;
        }

        if (playerX > fieldWidth - playerWidth) {
            playerX = fieldWidth - playerWidth;
        }

        if (shootCooldown > 0) {
            shootCooldown -= dt;
        }

        if (firePressed && shootCooldown <= 0) {
            bullets ~= Bullet(playerX + playerWidth / 2.0 - 2.0, playerY - 8.0, true);
            shootCooldown = 0.20;
        }
    }

    void updateBullets(double dt) {
        enum playerBulletSpeed = 460.0;
        enum enemyBulletSpeed = 250.0;

        foreach (i, ref bullet; bullets) {
            if (bullet.fromPlayer) {
                bullets[i].y -= playerBulletSpeed * dt;
            } else {
                bullets[i].y += enemyBulletSpeed * dt;
            }
        }

        Bullet[] filtered;
        foreach (bullet; bullets) {
            if (bullet.y > -20 && bullet.y < fieldHeight + 20) {
                filtered ~= bullet;
            }
        }
        bullets = filtered;
    }

    void updateEnemies(double dt) {
        if (enemyShootCooldown > 0) {
            enemyShootCooldown -= dt;
        }

        double minX = fieldWidth;
        double maxX = 0;

        foreach (ref enemy; enemies) {
            if (!enemy.alive) {
                continue;
            }

            enemy.x += enemyDirection * enemySpeed * dt;

            if (enemy.x < minX) {
                minX = enemy.x;
            }

            if (enemy.x + 34 > maxX) {
                maxX = enemy.x + 34;
            }
        }

        if (minX <= 8 || maxX >= fieldWidth - 8) {
            enemyDirection *= -1;
            foreach (ref enemy; enemies) {
                if (enemy.alive) {
                    enemy.y += 16;
                }
            }
        }

        if (enemyShootCooldown <= 0) {
            fireEnemyBullet();
            immutable baseCooldown = uniform(0.45, 1.15, rng);
            enemyShootCooldown = baseCooldown;
        }
    }

    void fireEnemyBullet() {
        Enemy[] aliveEnemies;
        foreach (enemy; enemies) {
            if (enemy.alive) {
                aliveEnemies ~= enemy;
            }
        }

        if (aliveEnemies.length == 0) {
            return;
        }

        immutable index = uniform(0, aliveEnemies.length, rng);
        immutable shooter = aliveEnemies[index];
        bullets ~= Bullet(shooter.x + 16, shooter.y + 24, false);
    }

    void handleCollisions() {
        bool[] removeBullet;
        removeBullet.length = bullets.length;

        foreach (bi, bullet; bullets) {
            if (bullet.fromPlayer) {
                foreach (ei, ref enemy; enemies) {
                    if (!enemy.alive) {
                        continue;
                    }

                    if (rectOverlap(bullet.x, bullet.y, 4, 10, enemy.x, enemy.y, 34, 24)) {
                        enemies[ei].alive = false;
                        removeBullet[bi] = true;
                        score += 10;
                        break;
                    }
                }
            } else {
                if (rectOverlap(bullet.x, bullet.y, 4, 10, playerX, playerY, playerWidth, playerHeight)) {
                    removeBullet[bi] = true;
                    lives--;
                    if (lives <= 0) {
                        gameOver = true;
                    }
                }
            }
        }

        Bullet[] filtered;
        foreach (i, bullet; bullets) {
            if (!removeBullet[i]) {
                filtered ~= bullet;
            }
        }
        bullets = filtered;
    }

    void updateGameState() {
        int aliveCount = 0;
        foreach (enemy; enemies) {
            if (enemy.alive) {
                aliveCount++;
                if (enemy.y + 24 >= playerY) {
                    gameOver = true;
                }
            }
        }

        if (aliveCount == 0) {
            gameWon = true;
        }
    }

    bool rectOverlap(
        double ax,
        double ay,
        double aw,
        double ah,
        double bx,
        double by,
        double bw,
        double bh
    ) {
        return ax < bx + bw &&
               ax + aw > bx &&
               ay < by + bh &&
               ay + ah > by;
    }

    void updateStatus() {
        string msg = format("Score: %s   Lives: %s   Level: %s", score, lives, level);

        if (gameOver) {
            msg ~= "   GAME OVER (Press R to restart)";
        } else if (gameWon) {
            msg ~= "   YOU WIN! (Press R to restart)";
        } else {
            msg ~= "   Controls: A/D move, Space fire";
        }

        statusLabel.setText(msg);
    }

    bool onKeyPress(Event event, Widget _) {
        immutable key = event.key.keyval;

        if (key == cast(uint) 'a' || key == cast(uint) 'A') {
            leftPressed = true;
            return true;
        }

        if (key == cast(uint) 'd' || key == cast(uint) 'D') {
            rightPressed = true;
            return true;
        }

        if (key == cast(uint) ' ') {
            firePressed = true;
            return true;
        }

        if (key == cast(uint) 'r' || key == cast(uint) 'R') {
            if (gameOver || gameWon) {
                resetGame();
            }
            return true;
        }

        return false;
    }

    bool onKeyRelease(Event event, Widget _) {
        immutable key = event.key.keyval;

        if (key == cast(uint) 'a' || key == cast(uint) 'A') {
            leftPressed = false;
            return true;
        }

        if (key == cast(uint) 'd' || key == cast(uint) 'D') {
            rightPressed = false;
            return true;
        }

        if (key == cast(uint) ' ') {
            firePressed = false;
            return true;
        }

        return false;
    }

    bool onDraw(Scoped!Context context, Widget widget) {
        immutable width = widget.getAllocatedWidth();
        immutable height = widget.getAllocatedHeight();

        drawBackground(context, width, height);
        drawPlayer(context);
        drawEnemies(context);
        drawBullets(context);

        return true;
    }

    void drawBackground(ref Scoped!Context context, int width, int height) {
        context.setSourceRgb(0.03, 0.04, 0.10);
        context.rectangle(0, 0, width, height);
        context.fill();

        context.setSourceRgb(0.10, 0.12, 0.18);
        context.rectangle(0, playerY + playerHeight + 8, width, 2);
        context.fill();
    }

    void drawPlayer(ref Scoped!Context context) {
        context.setSourceRgb(0.25, 0.95, 0.35);
        context.rectangle(playerX, playerY, playerWidth, playerHeight);
        context.fill();
    }

    void drawEnemies(ref Scoped!Context context) {
        foreach (enemy; enemies) {
            if (!enemy.alive) {
                continue;
            }

            context.setSourceRgb(0.85, 0.92, 0.28);
            context.rectangle(enemy.x, enemy.y, 34, 24);
            context.fill();

            context.setSourceRgb(0.10, 0.15, 0.05);
            context.rectangle(enemy.x + 6, enemy.y + 7, 6, 6);
            context.rectangle(enemy.x + 22, enemy.y + 7, 6, 6);
            context.fill();
        }
    }

    void drawBullets(ref Scoped!Context context) {
        foreach (bullet; bullets) {
            if (bullet.fromPlayer) {
                context.setSourceRgb(0.80, 0.95, 1.0);
            } else {
                context.setSourceRgb(1.0, 0.35, 0.30);
            }

            context.rectangle(bullet.x, bullet.y, 4, 10);
            context.fill();
        }
    }
}

int main(string[] args) {
    Main.init(args);

    auto gameWindow = new SpaceInvadersWindow();
    gameWindow.showAll();

    Main.run();
    return 0;
}
