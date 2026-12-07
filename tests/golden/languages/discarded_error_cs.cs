class ParseCount
{
    public static int Discards(string input)
    {
        int.TryParse(input, out var count);
        return count;
    }

    public static int Checks(string input)
    {
        if (!int.TryParse(input, out var count))
            return 0;
        return count;
    }

    public static bool Propagates(string input)
    {
        return int.TryParse(input, out _);
    }
}

class UnrelatedParser
{
    public static void TryParse(string value) { }

    public static void CallsCustomMethod(string input)
    {
        UnrelatedParser.TryParse(input);
    }
}
