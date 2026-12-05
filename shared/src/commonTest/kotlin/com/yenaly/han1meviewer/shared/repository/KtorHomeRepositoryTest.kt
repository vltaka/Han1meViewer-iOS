package com.yenaly.han1meviewer.shared.repository

import com.yenaly.han1meviewer.shared.network.testHttpClient
import com.yenaly.han1meviewer.shared.parser.KsoupHtmlParser
import com.yenaly.han1meviewer.shared.session.MemorySessionStore
import com.yenaly.han1meviewer.shared.test.runTest
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.http.HttpStatusCode
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class KtorHomeRepositoryTest {
    @Test
    fun loadsTrailerRailFromItsRealNavigationLinkNotCosplay() = runTest {
        val paths = mutableListOf<String>()
        val engine = MockEngine { request ->
            // A URL without an explicit slash has an empty encodedPath in
            // MockEngine; both forms represent the site's root resource.
            paths += request.url.encodedPath.ifEmpty { "/" }
            if (request.url.encodedPath == "/search") {
                assertEquals("新番預告", request.url.parameters["genre"])
                assertEquals("1", request.url.parameters["page"])
                respond("""<html><body><div class="content-padding-new">
                    <div class="horizontal-card"><a href="/watch?v=7777"></a>
                    <img src="/trailer.jpg"><div class="title">Trailer</div></div>
                    </div></body></html>""", HttpStatusCode.OK)
            } else {
                respond(homeWithTrailerNavigation(), HttpStatusCode.OK)
            }
        }
        val repository = KtorHomeRepository(
            sessionStore = MemorySessionStore(), baseUrl = "https://mirror.example",
            client = testHttpClient(engine), parser = KsoupHtmlParser("https://mirror.example"),
        )

        // The optional timeout must use real time, like the parser's Default
        // dispatcher; runTest could otherwise skip five seconds while parsing.
        val home = withContext(Dispatchers.Default) { repository.getHomePage() }

        assertEquals(listOf("/"), paths, "Primary home content should not wait for the optional trailer request")
        assertEquals("123", home.sections.single { it.key == "cosplay" }.items.single().videoCode)
        assertTrue(home.sections.single { it.key == "newAnimeTrailer" }.items.isEmpty())

        val enrichedHome = withContext(Dispatchers.Default) {
            repository.loadOptionalHomeSections(home)
        }
        assertEquals(listOf("/", "/search"), paths)
        val trailer = assertNotNull(
            enrichedHome.sections.singleOrNull { it.key == "newAnimeTrailer" },
            "Expected exactly one trailer section; section keys: ${enrichedHome.sections.map { it.key }}",
        )
        assertEquals(
            listOf("7777"), trailer.items.map { it.videoCode },
            "The successful trailer response must populate the trailer section",
        )
        assertTrue(trailer.moreUrl.orEmpty().contains("genre="))
    }

    @Test
    fun optionalTrailerFailureKeepsOtherHomeSectionsAndNeverCopiesCosplay() = runTest {
        val paths = mutableListOf<String>()
        val engine = MockEngine { request ->
            paths += request.url.encodedPath.ifEmpty { "/" }
            if (request.url.encodedPath == "/search") error("Trailer temporarily unavailable")
            respond(homeWithTrailerNavigation(), HttpStatusCode.OK)
        }
        val repository = KtorHomeRepository(
            sessionStore = MemorySessionStore(), baseUrl = "https://mirror.example",
            client = testHttpClient(engine), parser = KsoupHtmlParser("https://mirror.example"),
        )

        // The optional timeout must use real time, like the parser's Default
        // dispatcher; runTest could otherwise skip five seconds while parsing.
        val home = withContext(Dispatchers.Default) { repository.getHomePage() }
        assertEquals(listOf("/"), paths, "The primary feed should return before optional trailer work")
        assertEquals("123", home.sections.single { it.key == "cosplay" }.items.single().videoCode)

        val enrichedHome = withContext(Dispatchers.Default) {
            repository.loadOptionalHomeSections(home)
        }

        assertEquals(listOf("/", "/search"), paths, "The optional trailer request must actually run and fail")
        assertEquals("123", enrichedHome.sections.single { it.key == "cosplay" }.items.single().videoCode)
        assertTrue(enrichedHome.sections.single { it.key == "newAnimeTrailer" }.items.isEmpty())
    }

    private fun homeWithTrailerNavigation() = """
        <html><body>
          <a class="home-genre-tabs" href="/search?genre=新番預告">Trailers</a>
          <div id="home-rows-wrapper">
            <a class="horizontal-row-title" href="/search?genre=Cosplay&amp;sort=最新上傳">Cosplay</a>
            <div><div class="horizontal-card"><a href="/watch?v=123"></a>
              <img src="/cosplay.jpg"><div class="title">Cosplay</div>
            </div></div>
          </div>
        </body></html>
    """.trimIndent()

    @Test
    fun requestsCustomHomepagePathExactly() = runTest {
        var requestedUrl = ""
        val html = """
            <html><body>
              <div id="home-rows-wrapper">
                <div><div class="horizontal-card">
                  <a href="/watch?v=123"></a>
                  <img src="/cover.jpg">
                  <div class="title">Mirror video</div>
                </div></div>
              </div>
            </body></html>
        """.trimIndent()
        val engine = MockEngine { request ->
            requestedUrl = request.url.toString()
            respond(html, HttpStatusCode.OK)
        }
        val homeUrl = "https://mirror.example/enter"
        val repository = KtorHomeRepository(
            sessionStore = MemorySessionStore(),
            baseUrl = homeUrl,
            client = testHttpClient(engine),
            parser = KsoupHtmlParser(homeUrl),
        )

        repository.getHomePage()

        assertEquals(homeUrl, requestedUrl)
    }
}
