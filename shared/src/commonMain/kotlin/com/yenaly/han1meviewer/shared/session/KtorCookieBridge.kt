package com.yenaly.han1meviewer.shared.session

import com.yenaly.han1meviewer.shared.auth.LoginSessionMarker.hasConfirmedLogin
import com.yenaly.han1meviewer.shared.model.SessionCookie
import com.yenaly.han1meviewer.shared.network.SessionBoundHost
import com.yenaly.han1meviewer.shared.network.setCookieHeaders
import io.ktor.client.request.HttpRequestBuilder
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.request
import io.ktor.http.HttpHeaders
import io.ktor.http.Url

internal class KtorCookieBridge(
    private val sessionStore: SessionStore,
    baseUrl: String,
    private val videoLanguageProvider: () -> String = { "zht" },
) {
    private val url = Url(baseUrl)
    private val domain = url.host
    private val cookieHeaderProvider = CookieHeaderProvider(sessionStore)

    suspend fun hasConfirmedLogin(): Boolean {
        return sessionStore.loadCookies().hasConfirmedLogin(domain)
    }

    suspend fun applyStoredCookies(builder: HttpRequestBuilder) {
        val target = Url(builder.url.buildString())
        builder.headers.remove(HttpHeaders.Cookie)
        cookieHeaderProvider.buildCookieHeader(
            target.host, target.encodedPath.ifEmpty { "/" },
            target.protocol.name.equals("https", ignoreCase = true), videoLanguageProvider(),
        )?.let { builder.headers.append(HttpHeaders.Cookie, it) }
        builder.attributes.remove(SessionBoundHost)
        if (sessionStore.loadCookies().hasConfirmedLogin(target.host)) {
            builder.attributes.put(SessionBoundHost, target.host)
        }
    }

    suspend fun saveResponseCookies(response: HttpResponse) {
        val responseHost = response.request.url.host
        val cookies: List<SessionCookie> = SetCookieParser.parseAll(
            headers = response.headers.setCookieHeaders(),
            fallbackDomain = responseHost,
        ).filter { it.matchesDomain(responseHost) }
        cookieHeaderProvider.saveResponseCookies(cookies)
    }
}
