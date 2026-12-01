using Xunit;
public class GenTests
{
    [Fact] public void GeneratorOutputIsCompiledIn() => Assert.Equal("generated", Gen.Hello.Say());
}
public class TodoThing { }   // SPK001 must fire on this build (the analyzer ran)
