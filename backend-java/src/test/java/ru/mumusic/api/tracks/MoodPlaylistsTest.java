package ru.mumusic.api.tracks;

import static org.junit.jupiter.api.Assertions.*;
import java.util.List;
import org.junit.jupiter.api.Test;

class MoodPlaylistsTest {
    @Test void filtersEnforceArtistExclusionsAndKnownInstrumentalScore() {
        var songs = List.of(song(1,"Radiohead",.3,.3,.1), song(2,"Radiohead",.3,.8,.1),
                song(3,"Other",.3,.3,.1), song(4,"Radiohead",.3,.3,null),
                song(5,"Radiohead",.8,.3,.1));
        var f = new MoodPlaylists.Filters(List.of("radiohead"),List.of(MoodPlaylists.Mood.melancholy),
                List.of(MoodPlaylists.Mood.aggressive),true,30,3);
        var variants = MoodPlaylists.select(songs,f);
        assertEquals(1,variants.size());
        assertEquals(List.of(1L),variants.getFirst().tracks().stream().map(MoodPlaylists.Item::id).toList());
    }
    @Test void enoughDistinctFilesProduceThreeDifferentSets() {
        var songs = java.util.stream.IntStream.range(0,12)
                .mapToObj(i -> song(i,"artist"+i,.4,.1 + i*.07,.2)).toList();
        var f = new MoodPlaylists.Filters(List.of(),List.of(),List.of(),false,2,3);
        var variants = MoodPlaylists.select(songs,f);
        assertEquals(3,variants.size());
        assertTrue(variants.stream().allMatch(v -> v.seconds()==120));
    }
    @Test void genreFilterKeepsOnlyTracksWithConfidentMatchingTag() {
        var rock = song(1,"Rockers",.5,.5,.2,"{\"rock\": 0.4}");
        var weak = song(2,"AlmostRockers",.5,.5,.2,"{\"rock\": 0.2, \"pop\": 0.8}");
        var none = song(3,"Others",.5,.5,.2,"{}");
        var f = new MoodPlaylists.Filters(List.of(),List.of(),List.of(),false,30,3,
                List.of("rock"),null,null,null,null);
        var variants = MoodPlaylists.select(List.of(rock,weak,none),f);
        assertEquals(1,variants.size());
        assertEquals(List.of(1L),variants.getFirst().tracks().stream().map(MoodPlaylists.Item::id).toList());
    }
    @Test void genreKeyNormalizesCaseAndSeparators() {
        assertEquals("hiphop", MoodPlaylists.genreKey("Hip-Hop"));
        assertEquals("hiphop", MoodPlaylists.genreKey("hip_hop"));
        assertEquals("rnb", MoodPlaylists.genreKey("RnB"));
    }
    @Test void sanitizeKeepsGenreOnlyRequestOpenAndDropsInventedArtists() {
        var f = new MoodPlaylists.Filters(List.of("Русский рок","Coldplay"),
                List.of(MoodPlaylists.Mood.happy,MoodPlaylists.Mood.calm),
                List.of(MoodPlaylists.Mood.aggressive),false,30,3,List.of("rock"),.6,1.0,.3,.8);
        var cleaned = MoodPlaylists.sanitize("Русский рок", f, List.of("СерьГа","Sum 41 & Coldplay"));
        assertEquals(List.of("Coldplay"), cleaned.artists());
        assertTrue(cleaned.desired_moods().isEmpty());
        assertNull(cleaned.min_valence());
        assertNull(cleaned.max_energy());
        assertEquals(List.of("rock"), cleaned.genres());
    }
    @Test void sanitizeRemovesMoodsUnreachableWithinEnergyRange() {
        var f = new MoodPlaylists.Filters(List.of(),
                List.of(MoodPlaylists.Mood.calm,MoodPlaylists.Mood.happy),
                List.of(),false,30,3,List.of(),null,1.0,.5,1.0);
        var cleaned = MoodPlaylists.sanitize("спокойное и весёлое", f, List.of());
        assertEquals(List.of(MoodPlaylists.Mood.happy), cleaned.desired_moods());
    }
    @Test void artistOnlyRequestKeepsArtistAndOpensMood() {
        var f = new MoodPlaylists.Filters(List.of("Кино"),List.of(MoodPlaylists.Mood.happy),
                List.of(),false,45,3,List.of("rock"),.7,1.0,.6,1.0);
        var cleaned = MoodPlaylists.sanitize("послушай Кино", f, List.of("Coldplay"));
        // исполнителя не в каталоге оставляем: подбор честно скажет «нет треков»
        assertEquals(List.of("Кино"), cleaned.artists());
        assertTrue(cleaned.desired_moods().isEmpty());
        assertNull(cleaned.min_valence());
        assertNull(cleaned.max_energy());
        // жанр не упомянут — навязанный моделью жанр снимается
        assertTrue(cleaned.genres().isEmpty());
    }
    @Test void artistMatchAcceptsCompositePartsAndPartialNames() {
        assertTrue(MoodPlaylists.artistMatch("Coldplay","Coldplay"));
        assertTrue(MoodPlaylists.artistMatch("Chainz","2 Chainz & Wiz"));
        assertTrue(MoodPlaylists.artistMatch("2 chainz","2 Chainz"));
        assertTrue(MoodPlaylists.artistMatch("DEAR JANE","Dear Jane"));
        assertFalse(MoodPlaylists.artistMatch("Русский рок","СерьГа"));
        assertFalse(MoodPlaylists.artistMatch("a","Coldplay"));
    }
    private MoodPlaylists.Song song(long id,String artist,double valence,double arousal,Double voice) {
        return song(id,artist,valence,arousal,voice,null);
    }
    private MoodPlaylists.Song song(long id,String artist,double valence,double arousal,Double voice,String tags) {
        return new MoodPlaylists.Song(id,"Song"+id,artist,"hash"+id,60,valence,arousal,voice,"full_track",tags);
    }
}
