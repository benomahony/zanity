class Finding
{
    public int Line;
}

class Store
{
    public int Rows;
}

public static class Findings
{
    public static int SortFindings(Finding[] found)
    {
        return found.Length;
    }

    public static int CountFindings(Store store)
    {
        return store.Rows;
    }

    public static void DropFinding()
    {
    }
}
