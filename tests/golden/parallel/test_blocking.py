import asyncio
import subprocess
import time


async def test_process_completes():
    result = subprocess.run(['fixture'])
    assert result.returncode == 0


async def test_waits_for_result():
    time.sleep(1)
    assert await ready()


async def test_offloads_sync_helper():
    def blocking():
        return subprocess.check_output(['fixture'])

    result = await asyncio.to_thread(blocking)
    assert result


def test_sync_process():
    assert subprocess.call(['fixture']) == 0


async def test_uses_async_process():
    process = await asyncio.create_subprocess_exec('fixture')
    assert await process.wait() == 0
