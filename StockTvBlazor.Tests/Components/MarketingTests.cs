using Bunit;
using Bunit.TestDoubles;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using StockTvBlazor.Components.Pages;
using StockTvBlazor.Services;
using StockTvBlazor.Settings;

namespace StockTvBlazor.Tests.Components;

public class MarketingTests : BunitContext
{
	private readonly MarketingImageService _images = new(NullLogger<MarketingImageService>.Instance);
	private readonly SettingsService _settings = new(NullLogger<SettingsService>.Instance, new FileLoggerProvider());
	private readonly List<string> _navigations = [];

	public MarketingTests()
	{
		_images.Clear();
		_settings.OnNavigationRequested += _navigations.Add;
		Services.AddSingleton(_images);
		Services.AddSingleton(_settings);
	}

	protected override void Dispose(bool disposing)
	{
		_images.Clear();
		base.Dispose(disposing);
	}

	[Fact]
	public void WithoutImage_ShowsLogo()
	{
		var cut = Render<Marketing>();

		Assert.Equal("/images/StockTV_Logo1.png", cut.Find("img").GetAttribute("src"));
	}

	[Fact]
	public async Task OpenPage_FollowsUploadAndClear()
	{
		var cut = Render<Marketing>();

		Assert.True(await _images.SaveAsync([1], "werbung", ".png"));
		cut.WaitForAssertion(() => Assert.StartsWith("/marketing/image", cut.Find("img").GetAttribute("src")));

		_images.Clear();
		cut.WaitForAssertion(() => Assert.NotNull(cut.Find("img.marketing-logo")));
	}

	[Fact]
	public async Task ShowGamePage_NavigatesToActiveMode_AndLeavesSettingsPage()
	{
		await _settings.InitializeAsync();
		_settings.CurrentSettings.Game.CurrentModus = GameSettings.Modus.Training;

		_settings.SettingsPageActive = true;

		_settings.ShowGamePage();

		Assert.False(_settings.SettingsPageActive);
		Assert.Equal(["/training"], _navigations);
	}

	[Fact]
	public void ShowMarketingPage_NavigatesToMarketing_AndLeavesSettingsPage()
	{
		_settings.SettingsPageActive = true;

		_settings.ShowMarketingPage();

		Assert.False(_settings.SettingsPageActive);
		Assert.Equal(["/marketing"], _navigations);
	}

	[Fact]
	public void OpenPage_IgnoresRepeatedShow()
	{
		Render<Marketing>();
		var navigation = Services.GetRequiredService<BunitNavigationManager>();

		_settings.ShowMarketingPage();

		Assert.Empty(navigation.History);
	}
}
