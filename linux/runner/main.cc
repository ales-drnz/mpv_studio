#include <unistd.h>

#include <cstdio>

#include "my_application.h"

int main(int argc, char** argv) {
  int status;
  {
    g_autoptr(MyApplication) app = my_application_new();
    status = g_application_run(G_APPLICATION(app), argc, argv);
  }
  // Flutter leaves its engine running when the window closes, and its raster
  // thread may still draw while exit() lets the graphics driver take itself
  // down: the process then crashes (flutter/flutter#132404). So it ends
  // without the exit handlers. Dart has saved what it had to before it
  // allowed the exit. To be removed once flutter/flutter#198306 is released.
  std::fflush(nullptr);
  _exit(status);
}
