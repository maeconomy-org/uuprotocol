package io.recheck.uuidprotocol.common;

import lombok.extern.slf4j.Slf4j;
import org.springframework.context.event.ContextRefreshedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.EnumerablePropertySource;
import org.springframework.stereotype.Component;

import java.util.Set;
import java.util.TreeSet;

@Slf4j
@Component
public class AppContextEventListener {

    @EventListener
    public void handleContextRefreshed(ContextRefreshedEvent event) {
        printActiveProperties((ConfigurableEnvironment) event.getApplicationContext().getEnvironment());
    }

    private void printActiveProperties(ConfigurableEnvironment env) {

        System.out.println("************************* ACTIVE APP PROPERTIES ******************************");

        Set<String> seenProperties = new TreeSet<>();

        env.getPropertySources().forEach(propertySource -> {
            log.info("--- Property source: {}", propertySource.getName());

            if (propertySource instanceof EnumerablePropertySource<?> enumerablePropertySource) {
                for (String propertyName : enumerablePropertySource.getPropertyNames()) {
                    if (!seenProperties.add(propertyName)) {
                        continue;
                    }

                    String resolvedValue = env.getProperty(propertyName);
                    log.info("{} = {}", propertyName, resolvedValue);
                }
            } else {
                log.info("(non-enumerable source, skipping resolved value dump)");
            }
        });

        System.out.println("******************************************************************************");
    }
}
