package com.yenaly.han1meviewer.shared.home

import com.yenaly.han1meviewer.shared.auth.LoginSessionMarker
import com.yenaly.han1meviewer.shared.model.DomainError
import com.yenaly.han1meviewer.shared.model.DomainException
import com.yenaly.han1meviewer.shared.model.HomePage
import com.yenaly.han1meviewer.shared.model.HomeSection
import com.yenaly.han1meviewer.shared.model.HanimeInfo
import com.yenaly.han1meviewer.shared.repository.HomeRepository
import com.yenaly.han1meviewer.shared.session.MemorySessionStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class HomeFeatureTest {
    @Test
    fun forwardsWebsiteMoreUrlAndOmitsUnavailableTrailerRail() = runTest {
        val moreUrl = "https://mirror.example/search?genre=Cosplay&sort=最新上傳"
        val home = homePage(userId = null, username = null).copy(sections = listOf(
            HomeSection("cosplay", "cosplay", listOf(HanimeInfo("Example", "1", null, null)), moreUrl),
            HomeSection("newAnimeTrailer", "newAnimeTrailer", emptyList(), "https://mirror.example/search?genre=新番預告"),
        ))
        val snapshot = HomeFeature(repository = FakeHomeRepository(home)).loadHome()

        assertEquals(1, snapshot.sectionCount)
        assertEquals("cosplay", snapshot.homeSectionAt(0)?.key)
        assertEquals(moreUrl, snapshot.homeSectionAt(0)?.moreUrl)
    }

    @Test
    fun primaryFeedResolvesCurrentUserBeforeOptionalRailsLoad() = runTest {
        val baseHome = homePage(userId = "42", username = "Alice")
        val enrichedHome = baseHome.copy(sections = listOf(
            HomeSection("newAnimeTrailer", "newAnimeTrailer", listOf(HanimeInfo("Trailer", "777", null, null))),
        ))
        val repository = FakeHomeRepository(baseHome, enrichedHome)
        val expectedToken = Any()
        var resolvedUserId: String? = null
        var resolvedToken: Any? = null
        val feature = HomeFeature(
            repository = repository,
            userIdCacheToken = { expectedToken },
            onUserIdResolved = { userId, token, _ ->
                resolvedUserId = userId
                resolvedToken = token
            },
        )

        val primarySnapshot = feature.loadHome()
        assertEquals("Alice", primarySnapshot.username)
        assertEquals(0, repository.optionalLoadCount)
        assertEquals("42", resolvedUserId)
        assertTrue(resolvedToken === expectedToken)

        val enrichedSnapshot = feature.loadOptionalHomeSections()
        assertEquals(1, repository.optionalLoadCount)
        assertEquals("newAnimeTrailer", enrichedSnapshot?.homeSectionAt(0)?.key)
    }

    @Test
    fun dropsHomeResponseWhenSessionChangesDuringLoad() = runTest {
        var token: Any = Any()
        val repository = object : HomeRepository {
            override suspend fun getHomePage(): HomePage {
                token = Any()
                return homePage(userId = "old-user", username = "Old User")
            }
        }
        val feature = HomeFeature(repository = repository, userIdCacheToken = { token })

        assertFailsWith<CancellationException> { feature.loadHome() }
    }

    @Test
    fun skipsOptionalRailsAfterSessionChanges() = runTest {
        var token: Any = Any()
        val repository = FakeHomeRepository(homePage(userId = "42", username = "Alice"))
        val feature = HomeFeature(repository = repository, userIdCacheToken = { token })
        feature.loadHome()
        token = Any()

        assertEquals(null, feature.loadOptionalHomeSections())
        assertEquals(0, repository.optionalLoadCount)
    }

    @Test
    fun loadHomeClearsExpiredConfirmedLoginSession() = runTest {
        val store = MemorySessionStore(listOf(LoginSessionMarker.cookie()))
        var didClearSession = false
        val feature = HomeFeature(
            repository = FakeHomeRepository(homePage(userId = null, username = null)),
            sessionStore = store,
            onSessionCleared = { didClearSession = true },
        )

        val error = assertFailsWith<DomainException> {
            feature.loadHome()
        }

        assertTrue(error.error is DomainError.Auth)
        assertTrue(store.loadCookies().isEmpty())
        assertEquals(true, didClearSession)
    }

    @Test
    fun loadHomeAllowsLoggedOutHomeWithoutConfirmedLoginSession() = runTest {
        val feature = HomeFeature(
            repository = FakeHomeRepository(homePage(userId = null, username = null)),
            sessionStore = MemorySessionStore(),
        )

        val snapshot = feature.loadHome()

        assertEquals(null, snapshot.username)
        assertEquals(0, snapshot.sectionCount)
    }

    @Test
    fun loadHomeKeepsConfirmedLoginWhenUserIsPresent() = runTest {
        val store = MemorySessionStore(listOf(LoginSessionMarker.cookie()))
        val feature = HomeFeature(
            repository = FakeHomeRepository(homePage(userId = "42", username = "Alice")),
            sessionStore = store,
        )

        val snapshot = feature.loadHome()

        assertEquals("Alice", snapshot.username)
        assertTrue(store.loadCookies().isNotEmpty())
    }

    private class FakeHomeRepository(
        private val homePage: HomePage,
        private val optionalHomePage: HomePage = homePage,
    ) : HomeRepository {
        var optionalLoadCount = 0
            private set

        override suspend fun getHomePage(): HomePage = homePage

        override suspend fun loadOptionalHomeSections(homePage: HomePage): HomePage {
            optionalLoadCount += 1
            return optionalHomePage
        }
    }

    private companion object {
        fun homePage(userId: String?, username: String?): HomePage {
            return HomePage(
                csrfToken = null,
                avatarUrl = null,
                username = username,
                banner = null,
                sections = emptyList(),
                userId = userId,
            )
        }
    }
}
