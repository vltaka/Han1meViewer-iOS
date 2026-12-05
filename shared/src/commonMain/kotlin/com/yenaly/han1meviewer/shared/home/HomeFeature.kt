package com.yenaly.han1meviewer.shared.home

import com.yenaly.han1meviewer.shared.auth.LoginSessionMarker.hasConfirmedLogin
import com.yenaly.han1meviewer.shared.model.DomainError
import com.yenaly.han1meviewer.shared.model.DomainException
import com.yenaly.han1meviewer.shared.repository.HomeRepository
import com.yenaly.han1meviewer.shared.session.SessionStore
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable

class HomeFeature(
    private val repository: HomeRepository,
    private val sessionStore: SessionStore? = null,
    private val onSessionCleared: () -> Unit = {},
    private val siteDomain: String = "hanime1.me",
    private val userIdCacheToken: () -> Any? = { null },
    private val onUserIdResolved: (String?, Any?, Boolean) -> Unit = { _, _, _ -> },
) {
    private var latestHomePage: com.yenaly.han1meviewer.shared.model.HomePage? = null
    private var latestHomeToken: Any? = null

    @Throws(Exception::class)
    suspend fun loadHome(): HomeFeedSnapshot {
        val cacheToken = userIdCacheToken()
        val homePage = repository.getHomePage()
        if (cacheToken !== userIdCacheToken()) {
            latestHomePage = null
            latestHomeToken = null
            throw CancellationException("Session changed while loading home")
        }
        val hasConfirmedLogin = sessionStore?.loadCookies()?.hasConfirmedLogin(siteDomain) == true
        if (hasConfirmedLogin &&
            homePage.userId.isNullOrBlank() &&
            homePage.username.isNullOrBlank()
        ) {
            sessionStore.clearLoginCookies(siteDomain)
            onSessionCleared()
            latestHomePage = null
            latestHomeToken = null
            throw DomainException(DomainError.Auth("Login session expired. Please sign in again."))
        }
        latestHomePage = homePage
        latestHomeToken = cacheToken
        onUserIdResolved(homePage.userId, cacheToken, hasConfirmedLogin)
        return snapshot(homePage)
    }

    /** Fetch optional home rails only after the primary feed can already render. */
    @Throws(Exception::class)
    suspend fun loadOptionalHomeSections(): HomeFeedSnapshot? {
        val homePage = latestHomePage ?: return null
        val sessionToken = latestHomeToken
        if (sessionToken !== userIdCacheToken()) {
            latestHomePage = null
            latestHomeToken = null
            return null
        }
        val enrichedPage = repository.loadOptionalHomeSections(homePage)
        if (latestHomePage !== homePage || sessionToken !== userIdCacheToken()) return null
        latestHomePage = enrichedPage
        return snapshot(enrichedPage)
    }

    private fun snapshot(homePage: com.yenaly.han1meviewer.shared.model.HomePage): HomeFeedSnapshot {
        val sections = homePage.sections.mapNotNull { section ->
            val videos = section.items.map { item ->
                HomeVideoSnapshot(
                    videoCode = item.videoCode,
                    title = item.title,
                    coverUrl = item.coverUrl,
                    duration = item.duration,
                    views = item.views,
                    uploadTime = item.uploadTime,
                    artist = item.currentArtist,
                    reviews = item.reviews,
                )
            }
            if (videos.isEmpty()) {
                null
            } else {
                HomeSectionSnapshot(
                    key = section.key,
                    title = section.key,
                    videos = videos.take(MAX_SECTION_VIDEOS),
                    moreUrl = section.moreUrl,
                )
            }
        }
        return HomeFeedSnapshot(
            username = homePage.username,
            avatarUrl = homePage.avatarUrl,
            bannerTitle = homePage.banner?.title,
            bannerDescription = homePage.banner?.description,
            bannerImageUrl = homePage.banner?.imageUrl,
            bannerVideoCode = homePage.banner?.videoCode,
            sectionCount = sections.size,
            itemCount = sections.sumOf { section -> section.videoCount() },
            capturedAtEpochMillis = homePage.capturedAtEpochMillis,
            sections = sections,
        )
    }

    private companion object {
        const val MAX_SECTION_VIDEOS = 12
    }
}

@Serializable
data class HomeFeedSnapshot(
    val username: String?,
    val avatarUrl: String?,
    val bannerTitle: String?,
    val bannerDescription: String?,
    val bannerImageUrl: String?,
    val bannerVideoCode: String?,
    val sectionCount: Int,
    val itemCount: Int,
    val capturedAtEpochMillis: Long = 0L,
    private val sections: List<HomeSectionSnapshot>,
) {
    fun homeSectionCount(): Int = sections.size

    fun homeSectionAt(index: Int): HomeSectionSnapshot? = sections.getOrNull(index)
}

@Serializable
data class HomeSectionSnapshot(
    val key: String,
    val title: String,
    private val videos: List<HomeVideoSnapshot>,
    val moreUrl: String? = null,
) {
    fun videoCount(): Int = videos.size

    fun videoAt(index: Int): HomeVideoSnapshot? = videos.getOrNull(index)
}

@Serializable
data class HomeVideoSnapshot(
    val videoCode: String,
    val title: String,
    val coverUrl: String?,
    val duration: String?,
    val views: String?,
    val uploadTime: String?,
    val artist: String?,
    val reviews: String?,
)
