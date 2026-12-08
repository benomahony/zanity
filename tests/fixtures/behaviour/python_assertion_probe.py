#!/usr/bin/env python3
from runpy import run_path
from sys import argv

run_path(argv[1], run_name="__main__")
