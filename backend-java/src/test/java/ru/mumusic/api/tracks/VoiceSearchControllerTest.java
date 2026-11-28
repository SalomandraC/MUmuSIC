package ru.mumusic.api.tracks;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import static org.junit.jupiter.api.Assertions.*;
import static ru.mumusic.api.tracks.VoiceSearchController.*;

class VoiceSearchControllerTest {
    private final List<Candidate> songs = List.of(new Candidate("404 heart","alice"), new Candidate("404 heart","bob"));

    @Test void uniqueArtistTypoUsesFastPath() {
        assertEquals(1,confidentMatch(new Search("404 hart bob",songs,false)));
        assertEquals(-1,confidentMatch(new Search("404 heart",songs,false)));
    }

    @Test void uncertainRequestUsesStructuredOllamaResponse() throws Exception {
        var server=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        var json=new ObjectMapper();
        server.createContext("/api/chat",exchange -> {
            var request=json.readTree(exchange.getRequestBody());
            boolean valid=request.path("model").asText().equals("test-model") &&
                    request.path("format").path("properties").has("index");
            byte[] body="{\"message\":{\"content\":\"{\\\"index\\\":1}\"}}".getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(valid?200:400,body.length);
            try(var out=exchange.getResponseBody()){out.write(body);}
        });
        server.start();
        try{
            var controller=new VoiceSearchController(json,"http://127.0.0.1:"+server.getAddress().getPort(),"test-model");
            assertEquals(1,controller.search(new Search("харт боб",songs,false)).get("index"));
        } finally {server.stop(0);}
    }
}
