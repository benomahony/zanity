import time


async def is_dialog_shown(client):
    await client.navigate("https://example.test")
    time.sleep(2)
    dialog = client.await_css("#dialog4")
    return client.is_displayed(dialog)


async def is_dialog_shown_after(client):
    await client.navigate("https://example.test")
    await client.stall(2)
    dialog = client.await_css("#dialog4")
    return client.is_displayed(dialog)
