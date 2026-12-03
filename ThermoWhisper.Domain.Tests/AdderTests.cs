using Dummy;

using Xunit;

namespace Dummy.Tests;

public class AdderTests
{
    [Fact]
    public void Adds() => Assert.Equal(3, Adder.Add(1, 2));
}
