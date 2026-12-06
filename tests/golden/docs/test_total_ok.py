def invoice_total(amount, tax):
    return amount + tax


def test_invoice_total():
    assert invoice_total(100, 10) == 110
