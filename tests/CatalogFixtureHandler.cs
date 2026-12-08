using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

// In-memory transport. The installer still exercises HttpClient, streaming and validation.
public class CumobCatalogFixtureHandler : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        var url = request.RequestUri;
        var key = Environment.GetEnvironmentVariable("CUMOB_TEST_EXPECTED_KEY");
        var version = Environment.GetEnvironmentVariable("CUMOB_CODEX_CLIENT_VERSION");
        var gemini = url.AbsolutePath.StartsWith("/v1beta/models", StringComparison.Ordinal);
        IEnumerable<string> googleKeys;
        bool authValid = gemini ? request.Headers.TryGetValues("x-goog-api-key", out googleKeys) && String.Join(",", googleKeys) == key :
            url.AbsolutePath == "/v1/codex/models" && url.Query == "?client_version=" + version &&
            request.Headers.Authorization != null && request.Headers.Authorization.ToString() == "Bearer " + key;
        if (url.Scheme != "https" || (url.Host != "api.cumob.com" && url.Host != "api.cumob.cn") || !authValid)
            throw new InvalidOperationException("Incorrect test catalog request");
        var log = Environment.GetEnvironmentVariable("CUMOB_TEST_REQUESTS");
        if (!String.IsNullOrEmpty(log)) File.AppendAllText(log, url.ToString() + Environment.NewLine);
        var mode = Environment.GetEnvironmentVariable("CUMOB_TEST_MODE");
        if (mode == "timeout") throw new TaskCanceledException("Simulated timeout");
        var status = mode == "401" ? HttpStatusCode.Unauthorized :
            mode == "redirect" ? HttpStatusCode.Redirect : HttpStatusCode.OK;
        byte[] data;
        if (mode == "oversize") data = new byte[1048577];
        else if (mode == "invalid-json") data = System.Text.Encoding.UTF8.GetBytes("not JSON");
        else if (gemini) data = System.Text.Encoding.UTF8.GetBytes(GetGeminiFixture(url, mode));
        else data = File.ReadAllBytes(Environment.GetEnvironmentVariable("CUMOB_TEST_CATALOG"));
        var response = new HttpResponseMessage(status) { Content = new ByteArrayContent(data) };
        if (mode == "redirect") response.Headers.Location = new Uri("https://untrusted.invalid/");
        return Task.FromResult(response);
    }

    private static string GeminiModel(string name, string method = "generateContent")
    {
        return "{\"name\":\"models/" + name + "\",\"supportedGenerationMethods\":[\"" + method + "\"]}";
    }

    private static string GetGeminiFixture(Uri url, string mode)
    {
        if (url.AbsolutePath == "/v1beta/models") {
            if (mode == "empty") return "{\"models\":[]}";
            if (url.Query == "?pageSize=1000&pageToken=next")
                return "{\"models\":[" + GeminiModel("gemini-4-argon") + "]}";
            if (url.Query == "?pageSize=1000")
                return "{\"models\":[" + GeminiModel("gemini-media", "embedContent") + "," + GeminiModel("gemini-first-chat") + "]" +
                    (mode == "fallback" ? "" : ",\"nextPageToken\":\"next\"") + "}";
        }
        if (url.AbsolutePath == "/v1beta/models/gemini-4-argon" || url.AbsolutePath == "/v1beta/models/gemini-first-chat")
            return GeminiModel(mode == "wrong-detail" ? "missing" : url.Segments[url.Segments.Length - 1]);
        throw new InvalidOperationException("Incorrect Gemini catalog request");
    }
}
