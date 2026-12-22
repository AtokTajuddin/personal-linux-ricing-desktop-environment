// Mimics how Zoom's screen-share toolbar opens its "More" menu under XWayland.
//
// Zoom (observed with xprop on 7.2.5):
//   as_toolbar: override-redirect, _NET_WM_WINDOW_TYPE_TOOLTIP, WM_HINTS input=True
//   main window: managed toplevel of the same process
// Clicking the toolbar opens an override-redirect menu that sets X focus on
// itself and closes as soon as it loses focus.
//
// Prints one line per event on stdout:
//   READY toolbar=<x>,<y>,<w>,<h>
//   MENU_FOCUSED
//   MENU_CLOSED_BY_FOCUS_LOSS
//   MENU_STAYED_OPEN            (menu still focused 1.5 s after opening)
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/select.h>
#include <time.h>

enum { TB_X = 1000, TB_Y = 650, TB_W = 250, TB_H = 50 };

static Display *dpy;

static void set_type(Window w, const char *type)
{
    Atom prop = XInternAtom(dpy, "_NET_WM_WINDOW_TYPE", False);
    Atom val  = XInternAtom(dpy, type, False);
    XChangeProperty(dpy, w, prop, XA_ATOM, 32, PropModeReplace, (unsigned char*)&val, 1);
}

static void set_input_hint(Window w, Bool input)
{
    XWMHints hints = {0};
    hints.flags = InputHint;
    hints.input = input;
    XSetWMHints(dpy, w, &hints);
}

static Window make_window(int x, int y, int w, int h, Bool override, unsigned long color)
{
    XSetWindowAttributes a = {0};
    a.override_redirect = override;
    a.background_pixel  = color;
    a.event_mask = ButtonPressMask | FocusChangeMask | StructureNotifyMask;
    return XCreateWindow(dpy, DefaultRootWindow(dpy), x, y, w, h, 0, CopyFromParent,
        InputOutput, CopyFromParent, CWOverrideRedirect | CWBackPixel | CWEventMask, &a);
}

static double now(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

int main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    dpy = XOpenDisplay(NULL);
    if (!dpy)
    {
        fprintf(stderr, "cannot open display\n");
        return 1;
    }

    Window main_win = make_window(50, 50, 300, 200, False, 0x3355aa);
    XStoreName(dpy, main_win, "fake-zoom-main");
    XClassHint ch = {"zoom", "zoom"};
    XSetClassHint(dpy, main_win, &ch);
    set_input_hint(main_win, True);
    XMapWindow(dpy, main_win);

    Window toolbar = make_window(TB_X, TB_Y, TB_W, TB_H, True, 0x22aa22);
    XStoreName(dpy, toolbar, "as_toolbar");
    XSetClassHint(dpy, toolbar, &ch);
    set_type(toolbar, "_NET_WM_WINDOW_TYPE_TOOLTIP");
    set_input_hint(toolbar, True);
    XMapWindow(dpy, toolbar);
    XFlush(dpy);
    printf("READY toolbar=%d,%d,%d,%d\n", TB_X, TB_Y, TB_W, TB_H);

    // Qt keeps popup windows around and only maps/unmaps them, so the
    // compositor already watches the menu's focus events when it is shown.
    Window menu = make_window(TB_X, TB_Y - 160, 200, 150, True, 0xaa2222);
    XStoreName(dpy, menu, "menu window");
    XSetClassHint(dpy, menu, &ch);
    set_type(menu, "_NET_WM_WINDOW_TYPE_POPUP_MENU");
    set_input_hint(menu, True);
    XFlush(dpy);
    int menu_open = 0;
    double menu_opened = 0;
    int menu_focused = 0, reported_open = 0;
    int fd = ConnectionNumber(dpy);

    for (;;)
    {
        while (XPending(dpy))
        {
            XEvent ev;
            XNextEvent(dpy, &ev);
            if (getenv("FZ_DEBUG") && ((ev.type == FocusIn) || (ev.type == FocusOut)))
            {
                fprintf(stderr, "dbg %s win=%s mode=%d detail=%d\n",
                    ev.type == FocusIn ? "FocusIn" : "FocusOut",
                    ev.xfocus.window == menu ? "menu" : ev.xfocus.window == toolbar ? "toolbar" : "main",
                    ev.xfocus.mode, ev.xfocus.detail);
            }

            if ((ev.type == ButtonPress) && (ev.xbutton.window == toolbar) && !menu_open)
            {
                menu_open = 1;
                XMapWindow(dpy, menu);
                XFlush(dpy);
                menu_opened = now();
                menu_focused = reported_open = 0;
            } else if ((ev.type == MapNotify) && (ev.xmap.window == menu) && menu_open)
            {
                XSetInputFocus(dpy, menu, RevertToParent, CurrentTime);
                XFlush(dpy);
            } else if ((ev.type == FocusIn) && (ev.xfocus.window == menu) &&
                       (ev.xfocus.mode == NotifyNormal) && (ev.xfocus.detail != NotifyPointer))
            {
                if (!menu_focused)
                {
                    printf("MENU_FOCUSED\n");
                }

                menu_focused = 1;
            } else if ((ev.type == FocusOut) && (ev.xfocus.window == menu) &&
                       (ev.xfocus.mode == NotifyNormal) &&
                       (ev.xfocus.detail != NotifyPointer) && (ev.xfocus.detail != NotifyInferior))
            {
                printf("MENU_CLOSED_BY_FOCUS_LOSS\n");
                XUnmapWindow(dpy, menu);
                XFlush(dpy);
                menu_open = 0;
            }
        }

        if (menu_open && menu_focused && !reported_open && (now() - menu_opened > 1.5))
        {
            printf("MENU_STAYED_OPEN\n");
            reported_open = 1;
        }

        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(fd, &fds);
        struct timeval tv = {0, 100000};
        select(fd + 1, &fds, NULL, NULL, &tv);
    }
}
