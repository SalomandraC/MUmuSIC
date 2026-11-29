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
    private MoodPlaylists.Song song(long id,String artist,double valence,double arousal,Double voice) {
        return new MoodPlaylists.Song(id,"Song"+id,artist,"hash"+id,60,valence,arousal,voice,"full_track");
    }
}
