using Microsoft.AspNetCore.Components;
using Microsoft.AspNetCore.Components.Forms;
using StockTvBlazor.Services;
using StockTvBlazor.Settings;

namespace StockTvBlazor.Components.Pages.SettingPages;

/// <summary>
/// Export und Import der Einstellungen von /themes. Eine Datei wird erst geprueft; uebernommen wird
/// sie nur nach Bestaetigung.
/// </summary>
public partial class ThemesTransfer
{
	private const long MaxFileBytes = 1024 * 1024;
	private const int MaxShownErrors = 10;

	[Inject] private SettingsService SettingsService { get; set; } = default!;
	[Inject] private ILogger<ThemesTransfer> Logger { get; set; } = default!;

	/// <summary>Nach dem Uebernehmen: Der Editor muss seine Kopie des Themes neu laden.</summary>
	[Parameter] public EventCallback OnImported { get; set; }

	private string _fileName = "";
	private IReadOnlyList<string> _errors = [];
	private ThemesExportFile? _pending;
	private bool _imported;

	private int UpdatedCount => _pending!.CustomThemes.Count(
		t => SettingsService.CurrentSettings.UI.CustomThemes.Any(existing => existing.Id == t.Id));

	private int NewCount => _pending!.CustomThemes.Count - UpdatedCount;

	private async Task OnFileSelectedAsync(InputFileChangeEventArgs e)
	{
		Reset();
		_fileName = e.File.Name;

		if (e.File.Size > MaxFileBytes)
		{
			_errors = ["Die Datei ist zu groß (höchstens 1 MB)."];
			return;
		}

		try
		{
			using var reader = new StreamReader(e.File.OpenReadStream(MaxFileBytes));
			var result = ThemesExportFile.Parse(await reader.ReadToEndAsync());
			_pending = result.File;
			_errors = result.Errors;
		}
		catch (Exception ex)
		{
			Logger.LogWarning(ex, "Themes-Datei konnte nicht gelesen werden");
			_errors = ["Die Datei konnte nicht gelesen werden: " + ex.Message];
		}
	}

	private async Task ApplyAsync()
	{
		if (_pending is null) return;

		SettingsService.ImportThemes(_pending);
		_pending = null;
		_imported = true;

		await OnImported.InvokeAsync();
	}

	private void Reset()
	{
		_errors = [];
		_pending = null;
		_imported = false;
	}
}
