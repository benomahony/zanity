from subprocess import call as run_status

def discard_status():
    run_status(["fixed-tool"])

def propagate_status():
    return run_status(["fixed-tool"])

def check_status():
    if run_status(["fixed-tool"]):
        raise RuntimeError("command failed")
