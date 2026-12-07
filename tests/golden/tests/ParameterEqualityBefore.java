import java.util.Objects;

// Reduced from a Vassal value type that did not override hashCode.
final class ParameterEqualityBefore {
    private final String name;

    ParameterEqualityBefore(String name) {
        this.name = name;
    }

    @Override
    public boolean equals(Object other) {
        return other instanceof ParameterEqualityBefore value
            && Objects.equals(name, value.name);
    }
}
