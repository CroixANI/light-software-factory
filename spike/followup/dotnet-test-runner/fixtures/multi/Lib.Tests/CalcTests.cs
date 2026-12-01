using Xunit;
public class LibCalcTests
{
    [Fact] public void Adds() => Assert.Equal(7, Lib.Calc.Add(3, 4));
}
