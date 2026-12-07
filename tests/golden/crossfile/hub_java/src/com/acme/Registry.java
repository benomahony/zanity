package com.acme;

import com.acme.billing.Billing;
import com.acme.shipping.Shipping;
import com.acme.tax.Tax;

public class Registry {
    public static final int HANDLERS = 3;
    public int total() { return Billing.handle() + Shipping.handle() + Tax.handle(); }
}
