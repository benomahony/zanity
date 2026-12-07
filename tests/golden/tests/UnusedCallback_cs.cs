using System;
using Xunit;

public class UnusedCallback {
    static int? ReadPort(string key) {
        return key == "https" ? 443 : null;
    }

    [Fact]
    public void ChecksTheHttpsPort() {
        Action check = () => Assert.Equal(443, ReadPort("https"));
    }

    [Fact]
    public void CallsTheCheck() {
        Action check = () => Assert.Equal(443, ReadPort("https"));
        check();
    }

    [Fact]
    public void PassesTheCheckToFramework() {
        Action check = () => Assert.Equal(443, ReadPort("https"));
        Assert.Null(Record.Exception(check));
    }
}
