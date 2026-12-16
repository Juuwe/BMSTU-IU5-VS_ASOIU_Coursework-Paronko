#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <vpi_user.h>

static struct termios original;
static int active;
static int old_flags;
static volatile sig_atomic_t interrupted;

static void handle_signal(int signum) {
    interrupted = signum;
}

static void restore_terminal(void) {
    if (!active) return;
    tcsetattr(STDIN_FILENO, TCSANOW, &original);
    fcntl(STDIN_FILENO, F_SETFL, old_flags);
    fputs("\033[?25h\033[0m\n", stdout);
    fflush(stdout);
    active = 0;
}

static int initialize(void) {
    struct termios raw;
    if (!isatty(STDIN_FILENO) || tcgetattr(STDIN_FILENO, &original) != 0) {
        fputs("Pong requires an interactive terminal.\n", stderr);
        return 0;
    }
    old_flags = fcntl(STDIN_FILENO, F_GETFL);
    if (old_flags == -1) return 0;
    raw = original;
    raw.c_lflag &= (tcflag_t)~(ICANON | ECHO);
    raw.c_cc[VMIN] = 0;
    raw.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSANOW, &raw) != 0) return 0;
    if (fcntl(STDIN_FILENO, F_SETFL, old_flags | O_NONBLOCK) == -1) {
        tcsetattr(STDIN_FILENO, TCSANOW, &original);
        return 0;
    }
    active = 1;
    atexit(restore_terminal);
    signal(SIGINT, handle_signal);
    signal(SIGTERM, handle_signal);
    fputs("\033[2J\033[?25l", stdout);
    return 1;
}

static PLI_INT32 frame(PLI_BYTE8 *unused) {
    (void)unused;
    static int started;
    if (!started) {
        if (!initialize()) { vpi_control(vpiFinish, 1); return 0; }
        started = 1;
    }
    if (interrupted) { restore_terminal(); vpi_control(vpiFinish, 0); return 0; }
    vpiHandle call = vpi_handle(vpiSysTfCall, NULL);
    vpiHandle iterator = vpi_iterate(vpiArgument, call);
    vpiHandle button_arg = vpi_scan(iterator);
    vpiHandle rows_arg = vpi_scan(iterator);
    vpiHandle score_arg = vpi_scan(iterator);
    vpi_free_object(iterator);
    s_vpi_value value;
    unsigned buttons = 0;
    char c;
    ssize_t count;
    while ((count = read(STDIN_FILENO, &c, 1)) == 1) {
        if (c == 'q' || c == 'Q') { restore_terminal(); vpi_control(vpiFinish, 0); return 0; }
        if (c == 'w' || c == 'W') buttons |= 1;
        if (c == 's' || c == 'S') buttons |= 2;
        if (c == 'i' || c == 'I') buttons |= 4;
        if (c == 'k' || c == 'K') buttons |= 8;
    }
    if (count < 0 && errno != EAGAIN && errno != EWOULDBLOCK) {
        perror("terminal read"); restore_terminal(); vpi_control(vpiFinish, 1); return 0;
    }
    value.format = vpiIntVal;
    value.value.integer = (PLI_INT32)buttons;
    vpi_put_value(button_arg, &value, NULL, vpiNoDelay);
    value.format = vpiVectorVal;
    vpi_get_value(rows_arg, &value);
    unsigned row[8];
    for (int y = 0; y < 8; ++y)
        row[y] = ((unsigned)value.value.vector[y / 2].aval >> (16 * (y % 2))) & 0xffu;
    value.format = vpiIntVal;
    vpi_get_value(score_arg, &value);
    unsigned score = (unsigned)value.value.integer;
    printf("\033[H PONG  |  left %u : %u right\n", score & 255u, (score >> 8) & 255u);
    puts(" +----------------+");
    for (int y = 0; y < 8; ++y) {
        fputs(" |", stdout);
        for (int x = 0; x < 8; ++x) fputs(row[y] & (1u << x) ? "##" : "  ", stdout);
        puts("|");
    }
    puts(" +----------------+");
    puts(" W/S left   I/K right   Q quit ");
    fflush(stdout);
    struct timespec delay = {0, 30000000L};
    nanosleep(&delay, NULL);
    return 0;
}

static void register_tasks(void) {
    s_vpi_systf_data data = {0};
    data.type = vpiSysTask;
    data.tfname = "$pong_frame";
    data.calltf = frame;
    vpi_register_systf(&data);
}
void (*vlog_startup_routines[])(void) = {register_tasks, 0};
