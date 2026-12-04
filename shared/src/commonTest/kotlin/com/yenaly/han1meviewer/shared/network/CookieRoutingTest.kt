package com.yenaly.han1meviewer.shared.network

import com.yenaly.han1meviewer.shared.auth.LoginSessionMarker
import com.yenaly.han1meviewer.shared.model.DomainException
import com.yenaly.han1meviewer.shared.model.SessionCookie
import com.yenaly.han1meviewer.shared.repository.KtorVideoRepository
import com.yenaly.han1meviewer.shared.session.KtorCookieBridge
import com.yenaly.han1meviewer.shared.session.MemorySessionStore
import com.yenaly.han1meviewer.shared.test.runTest
import io.ktor.client.HttpClient
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.HttpMethod
import io.ktor.http.content.OutgoingContent
import io.ktor.http.parseQueryString
import io.ktor.http.headersOf
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CookieRoutingTest {
    @Test
    fun fallbackRebuildsCookiesAndPersistsUnderActualResponseHost() = runTest {
        val store = MemorySessionStore(listOf(
            SessionCookie(name = "hanime1_session", value = "primary", domain = "hanime1.me"),
            SessionCookie(name = "backup_only", value = "backup", domain = "hanime1.com"),
        ))
        val bridge = KtorCookieBridge(store, "https://hanime1.me")
        val sent = mutableListOf<Pair<String, String>>()
        val engine = MockEngine { request ->
            sent += request.url.host to request.headers[HttpHeaders.Cookie].orEmpty()
            if (request.url.host == "hanime1.me") {
                respond("<script>window._cf_chl_opt={}</script>", HttpStatusCode.ServiceUnavailable)
            } else {
                respond("ok", HttpStatusCode.OK, headersOf(HttpHeaders.SetCookie, "hanime1_session=backup; Path=/"))
            }
        }
        val client = createHan1meHttpClient(
            engine = engine, applyCookies = bridge::applyStoredCookies, saveCookies = bridge::saveResponseCookies,
        )
        try {
            val response = client.get("https://hanime1.me/watch")
            assertEquals("ok", response.bodyAsText())
            bridge.saveResponseCookies(response)
            assertTrue(sent.first().second.contains("hanime1_session=primary"))
            assertTrue(sent.size >= 2)
            for ((host, header) in sent.drop(1)) {
                assertEquals("hanime1.com", host)
                assertFalse(header.contains("hanime1_session=primary"))
                assertTrue(header.contains("backup_only=backup"))
            }
            val saved = store.loadCookies()
            assertEquals("primary", saved.single { it.name == "hanime1_session" && it.domain == "hanime1.me" }.value)
            assertEquals("backup", saved.single { it.name == "hanime1_session" && it.domain == "hanime1.com" }.value)
        } finally { client.close() }
    }

    @Test
    fun confirmedLoginNeverFallsBackToAnAnonymousDomain() = runTest {
        val store = MemorySessionStore(listOf(
            SessionCookie(name = "hanime1_session", value = "primary", domain = "hanime1.me"),
            LoginSessionMarker.cookie("hanime1.me"),
        ))
        val bridge = KtorCookieBridge(store, "https://hanime1.me")
        val hosts = mutableListOf<String>()
        val engine = MockEngine { request ->
            hosts += request.url.host
            if (request.url.host == "hanime1.me") {
                respond("<script>window._cf_chl_opt={}</script>", HttpStatusCode.ServiceUnavailable)
            } else { respond("anonymous page", HttpStatusCode.OK) }
        }
        val client = createHan1meHttpClient(engine = engine, applyCookies = bridge::applyStoredCookies)
        try {
            assertFailsWith<DomainException> { client.get("https://hanime1.me/") }
            assertEquals(listOf("hanime1.me"), hosts)
            assertTrue(store.loadCookies().any { it.name == "hanime1_session" && it.value == "primary" })
        } finally { client.close() }
    }

    @Test
    fun responseCannotSetCookieForAnotherSite() = runTest {
        val store = MemorySessionStore()
        val bridge = KtorCookieBridge(store, "https://hanime1.me")
        val client = HttpClient(MockEngine {
            respond("ok", HttpStatusCode.OK, headersOf(HttpHeaders.SetCookie to listOf(
                "host_only=backup; Path=/", "injected=bad; Domain=hanime1.me; Path=/",
            )))
        })
        try {
            bridge.saveResponseCookies(client.get("https://hanime1.com/"))
            val saved = store.loadCookies()
            assertEquals(1, saved.size)
            assertEquals("host_only", saved.single().name)
            assertEquals("hanime1.com", saved.single().domain)
        } finally { client.close() }
    }

    @Test
    fun mirrorMutationUsesItsActualPathScopedSession() = runTest {
        val store = MemorySessionStore(listOf(
            SessionCookie(name = "hanime1_session", value = "proxy-session", domain = "mirror.example", path = "/proxy"),
        ))
        var sentCookie: String? = null
        val client = HttpClient(MockEngine { request ->
            assertEquals("/proxy/like", request.url.encodedPath)
            assertEquals(HttpMethod.Post, request.method)
            val form = parseQueryString((request.body as OutgoingContent.ByteArrayContent).bytes().decodeToString())
            assertEquals("123", form["like-foreign-id"])
            assertEquals("42", form["like-user-id"])
            assertEquals("token", form["_token"])
            assertEquals("1", form["like-status"])
            assertEquals("token", request.headers["X-CSRF-TOKEN"])
            sentCookie = request.headers[HttpHeaders.Cookie]
            respond("ok", HttpStatusCode.OK)
        })
        try {
            val repository = KtorVideoRepository(store, baseUrl = "https://mirror.example/proxy", client = client)
            repository.setFavorite(videoCode = "123", userId = "42", csrfToken = "token", isFavorite = false)
            assertTrue(sentCookie.orEmpty().contains("hanime1_session=proxy-session"))
        } finally { client.close() }
    }
}
