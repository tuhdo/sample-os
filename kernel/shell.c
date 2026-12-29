#include "bios.h"
#include "shell.h"

/* The entire input and prompt fit on one 80-column BIOS text line. */
#define LINE_CAPACITY 64
#define DEMO_STEPS 8

static char line[LINE_CAPACITY];
static unsigned length;
static int overlong;
static unsigned demo_steps;
static int demo_started;

static void write_text(const char *text)
{
    while (*text)
        bios_putchar(*text++);
}

static void write_decimal(unsigned value)
{
    char digits[10];
    unsigned count = 0;

    do {
        digits[count++] = (char)('0' + value % 10);
        value /= 10;
    } while (value);
    while (count)
        bios_putchar(digits[--count]);
}

static int same_word(const char *a, const char *b)
{
    while (*a && *a == *b) {
        ++a;
        ++b;
    }
    return *a == *b;
}

static void execute(char *cmd)
{
    while (*cmd == ' ')
        ++cmd;
    if (*cmd == '\0')
        return;

    char *args = cmd;
    while (*args && *args != ' ')
        ++args;
    if (*args) {
        *args++ = '\0';
        while (*args == ' ')
            ++args;
    }

    if (same_word(cmd, "echo")) {
        write_text(args);
    } else if (*args) {
        write_text("Only echo takes arguments.");
    } else if (same_word(cmd, "help")) {
        write_text("help           list commands\r\n"
                   "echo TEXT      print text\r\n"
                   "ticks          BIOS ticks since midnight\r\n"
                   "demo           start an eight-step background job\r\n"
                   "tasks          show background job progress");
    } else if (same_word(cmd, "ticks")) {
        write_text("BIOS ticks: ");
        write_decimal(bios_ticks());
    } else if (same_word(cmd, "demo")) {
        if (demo_started && demo_steps < DEMO_STEPS) {
            write_text("Background job already running.");
        } else {
            demo_steps = 0;
            demo_started = 1;
            write_text("Background job queued.");
        }
    } else if (same_word(cmd, "tasks")) {
        write_text("background: ");
        if (demo_started) {
            write_decimal(demo_steps);
            write_text("/8");
        } else {
            write_text("idle");
        }
    } else {
        write_text("Unknown command: ");
        write_text(cmd);
    }
    write_text("\r\n");
}

void shell_init(void)
{
    length = 0;
    overlong = 0;
    demo_steps = 0;
    demo_started = 0;
    write_text("sample-os BIOS shell. Type help.\r\nos> ");
}

void shell_step(void)
{
    int key = bios_poll_key();
    if (key < 0)
        return;

    unsigned char ch = (unsigned char)key;
    if (ch == '\r') {
        write_text("\r\n");
        if (overlong) {
            /* Never execute a truncated command, even if its prefix was valid. */
            write_text("Line too long (63 characters max).\r\n");
        } else {
            line[length] = '\0';
            execute(line);
        }
        length = 0;
        overlong = 0;
        write_text("os> ");
    } else if (overlong) {
        /* Discard the rest of this line through Enter. */
    } else if (ch == '\b') {
        if (length) {
            --length;
            write_text("\b \b");
        }
    } else if (ch >= ' ' && ch <= '~') {
        if (length == sizeof line - 1) {
            overlong = 1;
            bios_putchar('\a');
        } else {
            line[length++] = (char)ch;
            bios_putchar((char)ch);
        }
    }
}

void shell_background_step(void)
{
    if (demo_started && demo_steps < DEMO_STEPS)
        ++demo_steps;
}
