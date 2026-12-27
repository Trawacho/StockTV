using System.Text.RegularExpressions;
using StockTvBlazor.Services;

namespace StockTvBlazor.Tests.Services;

public class FontServiceTests
{
	[Theory]
	[InlineData(null, "Roboto")]
	[InlineData("", "Roboto")]
	[InlineData("Segoe UI", "Roboto")]
	[InlineData("Barlow Semi Condensed", "Barlow Semi Condensed")]
	public void Resolve_UnknownFont_IsDefault(string? stored, string expected)
	{
		Assert.Equal(expected, FontService.Resolve(stored));
	}

	[Fact]
	public void EveryFont_IsShippedWithTheApp()
	{
		var dir = new DirectoryInfo(AppContext.BaseDirectory);
		while (dir is not null && !File.Exists(Path.Combine(dir.FullName, "StockTV.slnx")))
			dir = dir.Parent;
		Assert.NotNull(dir);
		var wwwroot = Path.Combine(dir.FullName, "StockTvBlazor", "wwwroot");
		var css = File.ReadAllText(Path.Combine(wwwroot, "css", "StockTV_Fonts.css"));

		foreach (var font in new FontService().GetAvailableFonts())
			Assert.Contains($"font-family: \"{font}\";", css);

		var files = Regex.Matches(css, @"url\(""\.\./fonts/([^""]+)""\)").Select(m => m.Groups[1].Value).ToList();
		Assert.NotEmpty(files);
		Assert.All(files, file => Assert.True(File.Exists(Path.Combine(wwwroot, "fonts", file)), file));
	}
}
