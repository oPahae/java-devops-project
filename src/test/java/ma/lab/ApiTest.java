package ma.lab;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@org.springframework.boot.test.autoconfigure.actuate.observability.AutoConfigureObservability
@AutoConfigureMockMvc
class ApiTest {
    static final String KEY = java.util.UUID.randomUUID().toString();
    @Autowired MockMvc mvc;

    @DynamicPropertySource
    static void token(DynamicPropertyRegistry properties) {
        properties.add("lab.upload.token", () -> KEY);
    }

    @Test
    void pricing() throws Exception {
        mvc.perform(get("/api/quote?code=JAVA&quantity=10")).andExpect(status().isOk())
                .andExpect(jsonPath("$.totalCentimes").value(108000));
        mvc.perform(get("/api/quote?code=X&quantity=2")).andExpect(status().isNotFound());
        mvc.perform(get("/api/quote?code=JAVA&quantity=0")).andExpect(status().isBadRequest());
    }

    @Test
    void uploads() throws Exception {
        mvc.perform(multipart("/api/upload").file("file", new byte[20]).header("X-Upload-Token", KEY))
                .andExpect(status().isOk()).andExpect(jsonPath("$.bytes").value(20));
        mvc.perform(multipart("/api/upload").file("file", new byte[2]).header("X-Upload-Token", ""))
                .andExpect(status().isForbidden());
    }

    @Test
    void probes() throws Exception {
        for (String path : new String[]{"health/liveness", "health/readiness", "prometheus"}) {
            mvc.perform(get("/actuator/" + path)).andExpect(status().isOk());
        }
    }
}
