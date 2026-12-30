"""Command lines a shell parses, built at runtime or fixed."""
import asyncio
import subprocess
import subprocess as sp
from subprocess import Popen, run


def reported(folder, commands, container):
    subprocess.run(f"tar -cf backup.tar {folder}", shell=True)
    subprocess.run("tar -cf backup.tar " + folder, check=True, shell=True)
    subprocess.check_output("tar -cf backup.tar %s" % folder, shell=True)
    subprocess.check_call("tar -cf backup.tar {}".format(folder), shell=True)
    subprocess.call(folder, shell=True)
    sp.run(commands["pack"], shell=True)
    run(commands.pack, shell=True)
    Popen(args=folder, shell=True)
    Popen(shell=True, args=folder)
    subprocess.run("tar -cf " f"{folder}.tar " f"{folder}", shell=True)
    subprocess.run((f"tar -cf backup.tar {folder}"), shell=True)
    subprocess.run([f"tar -cf backup.tar {folder}"], shell=True)
    subprocess.run(["sh", "-c", f"tar -cf backup.tar {folder}"])
    subprocess.run(["docker", "exec", container, "/bin/bash", "-lc", folder])
    asyncio.run(asyncio.create_subprocess_shell(f"tar -cf backup.tar {folder}"))


def fixed(folder, container, windows):
    subprocess.run("tar -cf backup.tar data", shell=True)
    subprocess.run("tar -cf backup.tar " "data", shell=True)
    subprocess.run(("tar -cf backup.tar " "data"), shell=True)
    subprocess.run(args="tar -cf backup.tar data", shell=True)
    subprocess.run("dir" if windows else "ls", shell=True)
    subprocess.run(["tar", "-cf", "backup.tar", folder])
    subprocess.run(["tar", "-cf", "backup.tar", folder], shell=False)
    subprocess.run(["ls", folder], shell=True)
    subprocess.run(["sh", "-c", "tar -cf backup.tar data"])
    subprocess.run(["sh", "-c", 'tar -cf backup.tar "$1"', "sh", folder])
    subprocess.run(["docker", "exec", container, "sh", "-c", "ls"])
    subprocess.run(["grep", "-c", folder])
