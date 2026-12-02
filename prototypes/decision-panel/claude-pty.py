#!/usr/bin/env python3
"""One owned Claude terminal. No shell, packages, or unrelated session access."""
import errno
import fcntl
import os
import pty
import select
import signal
import struct
import sys
import termios

pid, terminal = pty.fork()
if pid == 0:
    os.execvp(sys.argv[1], sys.argv[1:])

fcntl.ioctl(terminal, termios.TIOCSWINSZ, struct.pack('HHHH', 45, 140, 0, 0))

def stop(signum, frame):
    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        pass

signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGINT, stop)
try:
    while True:
        readable, _, _ = select.select([terminal, sys.stdin.fileno()], [], [])
        if terminal in readable:
            try:
                output = os.read(terminal, 65536)
            except OSError as error:
                if error.errno == errno.EIO:
                    break
                raise
            if not output:
                break
            os.write(sys.stdout.fileno(), output)
        if sys.stdin.fileno() in readable:
            data = os.read(sys.stdin.fileno(), 65536)
            if not data:
                stop(signal.SIGTERM, None)
                break
            os.write(terminal, data)
finally:
    os.close(terminal)
    _, status = os.waitpid(pid, 0)
    sys.exit(os.waitstatus_to_exitcode(status))
