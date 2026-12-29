/* Host checks for shell parsing and the two bounded scheduler callbacks.
 *   cc -std=c11 -Wall -Wextra -Werror -Ikernel \
 *      tests/test_shell.c kernel/shell.c -o /tmp/test-shell && /tmp/test-shell
 */
#include "bios.h"
#include "shell.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static char output[2048];
static size_t used;
static int pending_key = -1;
static unsigned polls;

void bios_putchar(char ch)
{
    assert(used + 1 < sizeof output);
    output[used++] = ch;
    output[used] = '\0';
}

int bios_poll_key(void)
{
    int key = pending_key;
    pending_key = -1;
    ++polls;
    return key;
}

uint32_t bios_ticks(void)
{
    return 1234567;
}

static void expect(const char *text)
{
    if (strcmp(output, text) != 0) {
        fprintf(stderr, "got <%s>, expected <%s>\n", output, text);
        assert(0);
    }
    used = 0;
    output[0] = '\0';
}

static void key(int bios_ax)
{
    unsigned before = polls;
    pending_key = bios_ax;
    shell_step();
    assert(before + 1 == polls);
}

static void type(const char *text)
{
    while (*text)
        key(0x1000 | (unsigned char)*text++);
}

int main(void)
{
    shell_init();
    expect("sample-os BIOS shell. Type help.\r\nos> ");
    key(-1); key(0x4b00); key(0x48e0); key(0x1b); key('\b');
    expect("");
    type("\r ");
    type("  echo   hello  OS");
    type("!\b\r");
    expect("\r\nos>    echo   hello  OS!\b \b\r\nhello  OS\r\nos> ");
    type("echo\r");
    expect("echo\r\n\r\nos> ");
    type("ticks\r");
    expect("ticks\r\nBIOS ticks: 1234567\r\nos> ");
    type("tasks\r");
    expect("tasks\r\nbackground: idle\r\nos> ");
    type("demo\r");
    expect("demo\r\nBackground job queued.\r\nos> ");
    type("demo\r");
    expect("demo\r\nBackground job already running.\r\nos> ");
    shell_background_step();
    type("tasks\r");
    expect("tasks\r\nbackground: 1/8\r\nos> ");
    for (unsigned i = 0; i < 64; ++i) {
        key(-1);
        shell_background_step();
    }
    type("tasks\r");
    expect("tasks\r\nbackground: 8/8\r\nos> ");
    type("demo\r");
    expect("demo\r\nBackground job queued.\r\nos> ");
    type("help a\r");
    expect("help a\r\nOnly echo takes arguments.\r\nos> ");
    type("xyz\r");
    expect("xyz\r\nUnknown command: xyz\r\nos> ");
    type("help\r");
    assert(strstr(output, "demo           start an eight-step background job"));
    used = 0; output[0] = '\0';

    /* 63 printable bytes accepted; 64th rejects entire line, no prefix
       executed after Enter; next command is independent. */
    for (unsigned i = 0; i < 63; ++i)
        key('x');
    key('\r');
    assert(strstr(output, "Unknown command: "));
    used = 0; output[0] = '\0';
    type("echo ");
    for (unsigned i = 0; i < 100; ++i)
        key('x');
    type("\b\r");
    assert(strstr(output, "\a\r\nLine too long (63 characters max).\r\nos> "));
    assert(!strstr(output, "\r\nxxx"));
    used = 0; output[0] = '\0';
    type("echo ok\r");
    expect("echo ok\r\nok\r\nos> ");
    puts("shell tests passed");
}
