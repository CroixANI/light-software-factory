using Xunit;
public class CalcTests
{
    [Fact] public void Adds() => Assert.Equal(4, 2 + 2);
    [Theory, InlineData(1, 2, 3), InlineData(5, 5, 10)]
    public void AddsMany(int a, int b, int sum) => Assert.Equal(sum, a + b);
    // fails only when the harness asks for it: shows the exit code of a red run (SPK_FAIL=1)
    [Fact] public void FailsOnDemand() { if (System.Environment.GetEnvironmentVariable("SPK_FAIL") == "1") Assert.Fail("requested"); }
}
