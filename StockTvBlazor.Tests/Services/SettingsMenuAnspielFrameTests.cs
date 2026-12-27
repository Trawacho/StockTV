using Microsoft.Extensions.Logging.Abstractions;
using StockTvBlazor.Components.ViewModels;
using StockTvBlazor.Services;

namespace StockTvBlazor.Tests.Services;

/// <summary>Das Anspiel wird nur auf /themes eingestellt, nicht im Tastaturmenue (/settings).</summary>
public class SettingsMenuAnspielFrameTests
{
	[Fact]
	public async Task ArrowDownFromTheme_SelectsRichtung_WithoutAnspielRow()
	{
		var service = new SettingsService(NullLogger<SettingsService>.Instance, new FileLoggerProvider());
		await service.InitializeAsync();
		using var vm = new SettingsViewModel(service);
		Assert.True(vm.IsThemeActive);

		await service.ProcessKeyAsync("2");
		Assert.True(vm.IsRichtungActive);

		await service.ProcessKeyAsync("8");
		Assert.True(vm.IsThemeActive);
	}
}
