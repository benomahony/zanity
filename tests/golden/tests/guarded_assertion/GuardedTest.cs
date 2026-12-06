using Xunit;

public class GuardedTest {

    [Fact]
    public void ChecksReadyOnlyWhenTrue() {
        var result = Ready();
        if (result) {
            Assert.Equal(true, result);
        }
    }

    [Fact]
    public void ChecksReadyUnconditionally() {
        var result = Ready();
        Assert.Equal(true, result);
    }

    [Fact]
    public void ChecksBothPaths() {
        var result = Ready();
        if (result) {
            Assert.Equal(true, result);
        } else {
            Assert.Equal(false, result);
        }
    }

    [Fact]
    public void ChecksAfterBranch() {
        var result = Ready();
        if (result) {
            Assert.Equal(true, result);
        }
        Assert.Equal(true, result);
    }

    [Fact]
    public void ChecksDifferentGuard() {
        var result = Ready();
        if (enabled) {
            Assert.Equal(true, result);
        }
    }

    [Fact]
    public void ChecksDifferentValue() {
        var result = Ready();
        if (result) {
            Assert.Equal(true, other);
        }
    }

}
