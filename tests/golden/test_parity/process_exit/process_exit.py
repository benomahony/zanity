import os
import sys


def stop(code):
    sys.exit(code)


def main():
    os._exit(0)


if __name__ == "__main__":
    sys.exit(main())
