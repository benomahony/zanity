import java.util.Objects;

final class ParameterEqualityAfter {
    private final String name;

    ParameterEqualityAfter(String name) {
        this.name = name;
    }

    @Override
    public boolean equals(Object other) {
        return other instanceof ParameterEqualityAfter value
            && Objects.equals(name, value.name);
    }

    @Override
    public int hashCode() {
        return Objects.hashCode(name);
    }
}
