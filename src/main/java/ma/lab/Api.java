package ma.lab;

import java.io.IOException;
import java.util.Map;
import java.util.NoSuchElementException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api")
public class Api {
    private final Pricing pricing;
    private final String token;

    public Api(Pricing pricing, @Value("${lab.upload.token:}") String token) {
        this.pricing = pricing;
        this.token = token;
    }

    @GetMapping("/quote")
    public Pricing.Quote quote(@RequestParam String code, @RequestParam int quantity) {
        try {
            return pricing.quote(code, quantity);
        } catch (IllegalArgumentException e) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        } catch (NoSuchElementException e) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND);
        }
    }

    @PostMapping("/upload")
    public Map<String, Long> upload(@RequestHeader("X-Upload-Token") String key,
                                    @RequestParam MultipartFile file) throws IOException {
        if (token.isBlank() || !token.equals(key)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        }
        try (var stream = file.getInputStream()) {
            return Map.of("bytes", stream.transferTo(java.io.OutputStream.nullOutputStream()));
        }
    }
}
