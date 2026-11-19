# دليل دمج YouTube Music و Spotify والأغاني الرائجة في مشروع icerf-music

## الملفات المضافة
1. `Models.swift`: تعريف `MusicSource` (`youtubeMusic`, `spotify`, ...) والنموذج الموحد `SongTrack` مع دعم `isTrending` و `playableURL` و `externalURL`.
2. `CatalogProviders.swift`:
   - `YouTubeMusicProvider`: جلب الأغاني الرائجة (`mostPopular` لفئة الموسيقى) والبحث عبر YouTube Data API v3 أو عبر نقطة نهاية وسيطة (`MUSIC_BRIDGE_URL`) لإرجاع روابط صوتية أو قوائم رائجة.
   - `SpotifyProvider`: مصادقة `Client Credentials` وجلب الأغاني الرائجة والبحث عبر Spotify Web API.
   - `CatalogManager`: إدارة الحالة (`trendingTracks`, `searchResults`, `selectedSource`, `loadTrending()`, `performSearch(query:)`).
3. `TrendingAndDiscoverView.swift`: واجهة SwiftUI تعرض التبديل بين **YouTube Music** و **Spotify**، وتعرض **الأغاني الرائجة** تلقائياً عند الفتح، وتدعم البحث والتحديث بالسحب.

## خطوات الربط داخل المشروع
1. أضف الملفات الثلاثة إلى مجلد `Sources/` في المستودع `https://github.com/xte1/icerf-music.git` (وتأكد من تضمينها في `project.yml` أو Xcode target).
2. عيّن المفاتيح المطلوبة (`YOUTUBE_API_KEY` أو `SPOTIFY_CLIENT_ID` / `SPOTIFY_CLIENT_SECRET` أو `MUSIC_BRIDGE_URL`) في بيئة التشغيل أو طبقة الإعدادات.
3. اربط `onSelectTrack` في `TrendingAndDiscoverView` مع `PlayerManager` لتشغيل `track.playableURL` عند توفره، أو فتح `track.externalURL` عند عدم توفر بث مباشر.
