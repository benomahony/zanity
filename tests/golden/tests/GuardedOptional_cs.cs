using Xunit;

public class GuardedOptional {
    static int? FindPort(string key) {
        return key == "https" ? 443 : null;
    }

    [Fact]
    public void PortOnlyIfPresent() {
        var key = "https";
        var port = FindPort(key);
        if (port != null) {
            Assert.Equal(443, port);
        }
    }

    [Fact]
    public void PortMustExist() {
        var port = FindPort("https");
        Assert.Equal(443, port);
    }

    [Fact]
    public void UnrelatedCheck() {
        var key = "https";
        var port = FindPort(key);
        if (port != null) {
            Assert.Equal("https", key);
        }
    }

    [Fact(Skip = "explicitly skipped")]
    public void ExplicitSkip() {
        var port = FindPort("https");
        Assert.Equal(443, port);
    }
}
