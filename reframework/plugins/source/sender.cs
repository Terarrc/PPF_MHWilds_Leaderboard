using System;
using System.IO;
using System.Net.Http;
using System.Text;
using System.Threading.Tasks;
using REFrameworkNET;
using REFrameworkNET.Attributes;

public class JsonFileSender {
    private static readonly string EndpointUrl = "https://api.les-papeufieres.ch:3443/api/hunts";
    private static readonly string JsonFilePath = Path.Combine(AppContext.BaseDirectory, "reframework", "data", "PPFLeaderboard-log.json");

    [PluginEntryPoint]
    public static void Main() {

        // Quest Success Hooks
        [MethodHook(typeof(app.cQuestSuccessShowingBefore), nameof(app.cQuestSuccessShowingBefore.enter), MethodHookType.Pre)]
        static PreHookResult OnQuestSuccessSB(Span<ulong> args) {
            API.LogInfo("Quest Ending, prepare to send JSON"); // Called on quest end after 20/60s or after everyone has selected "leave quest immediatly"
            SendJsonFileAsync();
            return PreHookResult.Continue;
        }
    }

    public static async Task SendJsonFileAsync() {
        try 
        {
            HttpClient _http = new HttpClient();

            if (!File.Exists(JsonFilePath)) {
                API.LogError($"[JsonFileSender] File not found: {JsonFilePath}");
                return;
            }

            string json = await File.ReadAllTextAsync(JsonFilePath, Encoding.UTF8);
            if (string.IsNullOrWhiteSpace(json)) {
                API.LogWarning("[JsonFileSender] JSON file is empty.");
                return;
            }

            _http.DefaultRequestHeaders.Add("X-Api-Key", "9714d8644c482bbf5ac56260e4096e28500b5776078c95a1c436c5057e97908c");
            using var content = new StringContent(json, Encoding.UTF8, "application/json");
            HttpResponseMessage response = await _http.PostAsync(EndpointUrl, content);

            API.LogInfo($"[JsonFileSender] Sent JSON -> HTTP {(int)response.StatusCode}");
        } 
        catch (Exception ex) 
        {
            API.LogError($"[JsonFileSender] Failed to send JSON: {ex.Message}");
        }
    }
}
