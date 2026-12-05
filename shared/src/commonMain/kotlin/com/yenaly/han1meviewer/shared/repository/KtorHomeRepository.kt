package com.yenaly.han1meviewer.shared.repository

import com.yenaly.han1meviewer.shared.model.HomePage
import com.yenaly.han1meviewer.shared.model.SearchParams
import com.yenaly.han1meviewer.shared.network.createHan1meHttpClient
import com.yenaly.han1meviewer.shared.parser.KsoupHtmlParser
import com.yenaly.han1meviewer.shared.parser.HtmlParser
import com.yenaly.han1meviewer.shared.session.KtorCookieBridge
import com.yenaly.han1meviewer.shared.session.SessionStore
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.parameter
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpHeaders
import io.ktor.http.Url
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class KtorHomeRepository(
    private val sessionStore: SessionStore,
    private val baseUrl: String = HanimeNetworkDefaults.DEFAULT_BASE_URL,
    client: HttpClient? = null,
    private val parser: HtmlParser = KsoupHtmlParser(baseUrl),
    private val videoLanguageProvider: () -> String = { "zht" },
) : HomeRepository {
    private val cookieBridge = KtorCookieBridge(sessionStore, baseUrl, videoLanguageProvider)
    private val client: HttpClient = client ?: createHan1meHttpClient(saveCookies = cookieBridge::saveResponseCookies, isAlreadyLogin = cookieBridge::hasConfirmedLogin, applyCookies = cookieBridge::applyStoredCookies)

    override suspend fun getHomePage(): HomePage {
        val response = client.get(baseUrl) {
            header(HttpHeaders.UserAgent, HanimeNetworkDefaults.DEFAULT_USER_AGENT)
            header(HttpHeaders.Accept, "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
            cookieBridge.applyStoredCookies(this)
        }
        cookieBridge.saveResponseCookies(response)

        val isAlreadyLogin = cookieBridge.hasConfirmedLogin()
        val body = response.bodyAsText()
        val home = withContext(Dispatchers.Default) { parser.parseHome(body, isAlreadyLogin) }
        return home
    }

    override suspend fun loadOptionalHomeSections(homePage: HomePage): HomePage =
        fillTrailerSection(homePage)

    private suspend fun fillTrailerSection(home: HomePage): HomePage {
        // Some current home layouts expose trailers only as a navigation
        // link, not a rail. Fetch that real endpoint; never reuse Cosplay.
        val trailer = home.sections.firstOrNull { it.key == "newAnimeTrailer" && it.items.isEmpty() }
            ?: return home
        val moreUrl = trailer.moreUrl ?: return home
        val url = runCatching { Url(moreUrl) }.getOrNull() ?: return home
        val origin = Url(baseUrl)
        if (url.host != origin.host || url.protocol != origin.protocol || url.port != origin.port ||
            !url.encodedPath.endsWith("/search") ||
            url.parameters["genre"] != "新番預告") return home
        return try {
            withTimeoutOrNull(5_000L) {
                val response = client.get(moreUrl) {
                    header(HttpHeaders.UserAgent, HanimeNetworkDefaults.DEFAULT_USER_AGENT)
                    header(HttpHeaders.Accept, "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
                    parameter("page", 1)
                    cookieBridge.applyStoredCookies(this)
                }
                cookieBridge.saveResponseCookies(response)
                val body = response.bodyAsText()
                val result = withContext(Dispatchers.Default) {
                    parser.parseSearch(body, SearchParams(keyword = "", genre = "新番預告"), page = 1)
                }
                home.copy(sections = home.sections.map { section ->
                    if (section.key == "newAnimeTrailer") section.copy(items = result.items.take(12)) else section
                })
            } ?: home
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            // Optional trailer failure must not take down the whole home feed.
            // HomeFeature omits empty rails; it must never show another genre.
            home
        }
    }
}
