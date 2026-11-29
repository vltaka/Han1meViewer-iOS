package com.yenaly.han1meviewer.shared.repository

import com.yenaly.han1meviewer.shared.model.SearchParams
import com.yenaly.han1meviewer.shared.network.testHttpClient
import com.yenaly.han1meviewer.shared.parser.KsoupHtmlParser
import com.yenaly.han1meviewer.shared.session.MemorySessionStore
import com.yenaly.han1meviewer.shared.test.runTest
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.http.HttpStatusCode
import kotlin.test.Test
import kotlin.test.assertEquals

class KtorSearchRepositoryTest {
    @Test
    fun homeSectionQuickFiltersPreserveGenreAndPagination() = runTest {
        val requests = mutableListOf<Map<String, List<String>>>()
        val engine = MockEngine { request ->
            assertEquals("/custom/search", request.url.encodedPath)
            requests += request.url.parameters.entries().associate { it.key to it.value }
            respond("<html><body></body></html>", HttpStatusCode.OK)
        }
        val repository = KtorSearchRepository(
            sessionStore = MemorySessionStore(),
            baseUrl = "https://mirror.example/custom",
            client = testHttpClient(engine),
            parser = KsoupHtmlParser("https://mirror.example/custom"),
        )
        val filters = SearchParams(
            keyword = "",
            genre = "3DCG",
            tags = listOf("中文字幕", "劇情"),
            sort = "觀看次數",
            releaseDate = "過去 1 週",
            duration = "10 分鐘 +",
            broad = true,
        )

        repository.search(filters, page = 1)
        repository.search(filters, page = 2)
        // Clearing quick filters keeps the home-section genre constraint.
        repository.search(SearchParams(keyword = "", genre = filters.genre), page = 1)

        requests.take(2).forEachIndexed { index, query ->
            assertEquals(listOf((index + 1).toString()), query["page"])
            assertEquals(listOf("3DCG"), query["genre"])
            assertEquals(listOf("中文字幕", "劇情"), query["tags[]"])
            assertEquals(listOf("觀看次數"), query["sort"])
            assertEquals(listOf("過去 1 週"), query["date"])
            assertEquals(listOf("10 分鐘 +"), query["duration"])
            assertEquals(listOf("on"), query["broad"])
            assertEquals(null, query["query"])
        }
        assertEquals(mapOf("page" to listOf("1"), "genre" to listOf("3DCG")), requests.last())
    }

    @Test
    fun subscribedArtistUsesSubscriptionEndpointAndQuery() = runTest {
        var requestedPath = ""
        var requestedQuery: String? = null
        val html = """
            <html><body>
              <div class="subscriptions-nav"></div>
              <div class="content-padding-new">
                <div class="video-item-container" title="[Eros] Complete">
                  <a class="video-link" href="/watch?v=98758"></a>
                  <img class="main-thumb" src="/cover.jpg">
                  <div class="subtitle"><a>Eros • 4年前</a></div>
                </div>
              </div>
            </body></html>
        """.trimIndent()
        val engine = MockEngine { request ->
            requestedPath = request.url.encodedPath
            requestedQuery = request.url.parameters["query"]
            respond(html, HttpStatusCode.OK)
        }
        val repository = KtorSearchRepository(
            sessionStore = MemorySessionStore(),
            baseUrl = "https://mirror.example/custom",
            client = testHttpClient(engine),
            parser = KsoupHtmlParser("https://mirror.example/custom"),
        )

        val result = repository.searchSubscribedArtist("Eros", page = 1)

        assertEquals("/custom/subscriptions", requestedPath)
        assertEquals("Eros", requestedQuery)
        assertEquals("98758", result.items.single().videoCode)
    }
}
