# Spring Boot Performance Measurement & Optimization Guide

## 1. Performance Measurement Tools & Setup

### 1.1 Built-in Spring Boot Actuator
First, add Spring Boot Actuator to your `pom.xml` or `build.gradle`:

#### For Maven (pom.xml):
```xml
<dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-actuator</artifactId>
</dependency>
<dependency>
    <groupId>io.micrometer</groupId>
    <artifactId>micrometer-registry-prometheus</artifactId>
</dependency>
```

#### For Gradle (build.gradle):
```gradle
implementation 'org.springframework.boot:spring-boot-starter-actuator'
implementation 'io.micrometer:micrometer-registry-prometheus'
```

#### Configuration (application.yml):
```yaml
management:
  endpoints:
    web:
      exposure:
        include: "*"
  endpoint:
    health:
      show-details: always
    metrics:
      enabled: true
  metrics:
    export:
      prometheus:
        enabled: true
    distribution:
      percentiles-histogram:
        http.server.requests: true
      percentiles:
        http.server.requests: 0.5, 0.95, 0.99
      sla:
        http.server.requests: 10ms, 50ms, 100ms, 200ms, 500ms
```

### 1.2 Application Performance Monitoring (APM) Tools

#### Option A: Micrometer + Prometheus + Grafana Stack
```yaml
# docker-compose.yml for monitoring stack
version: '3.8'
services:
  prometheus:
    image: prom/prometheus:latest
    ports:
      - "9090:9090"
    volumes:
      - ./prometheus.yml:/etc/prometheus/prometheus.yml
    
  grafana:
    image: grafana/grafana:latest
    ports:
      - "3000:3000"
    environment:
      - GF_SECURITY_ADMIN_PASSWORD=admin
    volumes:
      - grafana-storage:/var/lib/grafana

volumes:
  grafana-storage:
```

#### Option B: New Relic
```gradle
// build.gradle
implementation 'com.newrelic.agent.java:newrelic-api:7.11.0'
```

#### Option C: AppDynamics
```gradle
// Add AppDynamics agent as JVM argument
// -javaagent:/path/to/appd/javaagent.jar
```

### 1.3 Custom Performance Metrics

```java
// CustomMetricsConfig.java
@Configuration
public class CustomMetricsConfig {
    
    @Bean
    public TimedAspect timedAspect(MeterRegistry registry) {
        return new TimedAspect(registry);
    }
    
    @Bean
    public CountedAspect countedAspect(MeterRegistry registry) {
        return new CountedAspect(registry);
    }
}

// Example controller with metrics
@RestController
@RequestMapping("/api")
public class PerformanceController {
    
    private final MeterRegistry meterRegistry;
    private final Counter requestCounter;
    private final Timer requestTimer;
    
    public PerformanceController(MeterRegistry meterRegistry) {
        this.meterRegistry = meterRegistry;
        this.requestCounter = Counter.builder("api.requests.total")
            .description("Total API requests")
            .register(meterRegistry);
        this.requestTimer = Timer.builder("api.requests.duration")
            .description("API request duration")
            .register(meterRegistry);
    }
    
    @GetMapping("/data")
    @Timed(value = "api.data.time", description = "Time taken to fetch data")
    @Counted(value = "api.data.count", description = "Number of data requests")
    public ResponseEntity<String> getData() {
        return requestTimer.recordCallable(() -> {
            requestCounter.increment();
            // Your business logic here
            return ResponseEntity.ok("Data");
        });
    }
}
```

## 2. Performance Testing Tools

### 2.1 JMeter Setup
```bash
# Download and setup JMeter
wget https://downloads.apache.org/jmeter/binaries/apache-jmeter-5.6.2.zip
unzip apache-jmeter-5.6.2.zip
cd apache-jmeter-5.6.2/bin
./jmeter
```

#### Sample JMeter Test Plan (test-plan.jmx):
```xml
<?xml version="1.0" encoding="UTF-8"?>
<jmeterTestPlan version="1.2">
  <hashTree>
    <TestPlan guiclass="TestPlanGui" testclass="TestPlan" testname="Spring Boot Performance Test">
      <elementProp name="TestPlan.arguments" elementType="Arguments" guiclass="ArgumentsPanel" testclass="Arguments" testname="User Defined Variables"/>
      <stringProp name="TestPlan.user_define_classpath"></stringProp>
      <boolProp name="TestPlan.serialize_threadgroups">false</boolProp>
    </TestPlan>
    <hashTree>
      <ThreadGroup guiclass="ThreadGroupGui" testclass="ThreadGroup" testname="Load Test">
        <stringProp name="ThreadGroup.on_sample_error">continue</stringProp>
        <elementProp name="ThreadGroup.main_controller" elementType="LoopController">
          <boolProp name="LoopController.continue_forever">false</boolProp>
          <stringProp name="LoopController.loops">100</stringProp>
        </elementProp>
        <stringProp name="ThreadGroup.num_threads">50</stringProp>
        <stringProp name="ThreadGroup.ramp_time">10</stringProp>
      </ThreadGroup>
    </hashTree>
  </hashTree>
</jmeterTestPlan>
```

### 2.2 Artillery.js (Modern Alternative)
```bash
npm install -g artillery
```

```yaml
# artillery-config.yml
config:
  target: 'http://localhost:8080'
  phases:
    - duration: 60
      arrivalRate: 10
    - duration: 120
      arrivalRate: 50
    - duration: 60
      arrivalRate: 100

scenarios:
  - name: "API Load Test"
    requests:
      - get:
          url: "/api/data"
      - post:
          url: "/api/users"
          json:
            name: "Test User"
            email: "test@example.com"
```

```bash
# Run the test
artillery run artillery-config.yml
```

### 2.3 Gatling (Scala-based)
```scala
// LoadTest.scala
import io.gatling.core.Predef._
import io.gatling.http.Predef._
import scala.concurrent.duration._

class LoadTest extends Simulation {
  val httpProtocol = http
    .baseUrl("http://localhost:8080")
    .acceptHeader("application/json")

  val scn = scenario("Spring Boot Load Test")
    .exec(http("Get Data")
      .get("/api/data"))
    .pause(1)

  setUp(
    scn.inject(
      rampUsersPerSec(1) to 100 during (2 minutes),
      constantUsersPerSec(100) during (5 minutes)
    )
  ).protocols(httpProtocol)
}
```

## 3. JVM Performance Monitoring

### 3.1 JVM Arguments for Performance Monitoring
```bash
# Add these JVM arguments to your Spring Boot application
java -jar \
  -Xms512m \
  -Xmx2g \
  -XX:+UseG1GC \
  -XX:+PrintGCDetails \
  -XX:+PrintGCTimeStamps \
  -Xloggc:gc.log \
  -XX:+UseStringDeduplication \
  -XX:+OptimizeStringConcat \
  -Dcom.sun.management.jmxremote \
  -Dcom.sun.management.jmxremote.port=9999 \
  -Dcom.sun.management.jmxremote.authenticate=false \
  -Dcom.sun.management.jmxremote.ssl=false \
  your-app.jar
```

### 3.2 VisualVM Setup
```bash
# Download VisualVM
wget https://github.com/oracle/visualvm/releases/download/2.1.7/visualvm_217.zip
unzip visualvm_217.zip
cd visualvm_217/bin
./visualvm
```

### 3.3 JProfiler Integration
```gradle
// build.gradle - Add JProfiler agent
configurations {
    jprofiler
}

dependencies {
    jprofiler 'com.jprofiler:jprofiler:13.0.3'
}
```

## 4. Database Performance Monitoring

### 4.1 Hibernate Statistics
```yaml
# application.yml
spring:
  jpa:
    properties:
      hibernate:
        generate_statistics: true
        session:
          events:
            log:
              LOG_QUERIES_SLOWER_THAN_MS: 100
logging:
  level:
    org.hibernate.SQL: DEBUG
    org.hibernate.type.descriptor.sql.BasicBinder: TRACE
    org.hibernate.stat: DEBUG
```

### 4.2 Database Connection Pool Monitoring
```java
// HikariCP Configuration
@Configuration
public class DatabaseConfig {
    
    @Bean
    @ConfigurationProperties("spring.datasource.hikari")
    public HikariDataSource dataSource() {
        HikariDataSource ds = new HikariDataSource();
        ds.setRegisterMbeans(true); // Enable JMX monitoring
        return ds;
    }
}
```

```yaml
# application.yml
spring:
  datasource:
    hikari:
      maximum-pool-size: 20
      minimum-idle: 5
      connection-timeout: 30000
      idle-timeout: 600000
      max-lifetime: 1800000
      leak-detection-threshold: 60000
```

## 5. Custom Performance Interceptors

### 5.1 Request Performance Interceptor
```java
@Component
public class PerformanceInterceptor implements HandlerInterceptor {
    
    private static final Logger logger = LoggerFactory.getLogger(PerformanceInterceptor.class);
    private final MeterRegistry meterRegistry;
    
    public PerformanceInterceptor(MeterRegistry meterRegistry) {
        this.meterRegistry = meterRegistry;
    }
    
    @Override
    public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) {
        request.setAttribute("startTime", System.currentTimeMillis());
        return true;
    }
    
    @Override
    public void afterCompletion(HttpServletRequest request, HttpServletResponse response, Object handler, Exception ex) {
        Long startTime = (Long) request.getAttribute("startTime");
        if (startTime != null) {
            long duration = System.currentTimeMillis() - startTime;
            
            Timer.Sample sample = Timer.start(meterRegistry);
            sample.stop(Timer.builder("http.request.duration")
                .tag("method", request.getMethod())
                .tag("uri", request.getRequestURI())
                .tag("status", String.valueOf(response.getStatus()))
                .register(meterRegistry));
                
            if (duration > 1000) { // Log slow requests
                logger.warn("Slow request: {} {} took {}ms", 
                    request.getMethod(), request.getRequestURI(), duration);
            }
        }
    }
}
```

### 5.2 Method-Level Performance Monitoring
```java
@Aspect
@Component
public class PerformanceAspect {
    
    private static final Logger logger = LoggerFactory.getLogger(PerformanceAspect.class);
    private final MeterRegistry meterRegistry;
    
    public PerformanceAspect(MeterRegistry meterRegistry) {
        this.meterRegistry = meterRegistry;
    }
    
    @Around("@annotation(org.springframework.web.bind.annotation.RequestMapping) || " +
            "@annotation(org.springframework.web.bind.annotation.GetMapping) || " +
            "@annotation(org.springframework.web.bind.annotation.PostMapping)")
    public Object measurePerformance(ProceedingJoinPoint joinPoint) throws Throwable {
        Timer.Sample sample = Timer.start(meterRegistry);
        
        try {
            return joinPoint.proceed();
        } finally {
            sample.stop(Timer.builder("method.execution.time")
                .tag("class", joinPoint.getTarget().getClass().getSimpleName())
                .tag("method", joinPoint.getSignature().getName())
                .register(meterRegistry));
        }
    }
}
```

## 6. Performance Testing Steps

### Step 1: Baseline Measurement
1. Start your Spring Boot application with monitoring enabled
2. Run a simple load test with 1-10 concurrent users
3. Record baseline metrics:
   - Response times (p50, p95, p99)
   - Throughput (requests/second)
   - Error rate
   - CPU and memory usage
   - Database connection pool stats

### Step 2: Load Testing
1. Gradually increase load: 10, 50, 100, 200, 500 concurrent users
2. Monitor for performance degradation points
3. Identify bottlenecks using APM tools

### Step 3: Stress Testing
1. Push the system beyond expected load
2. Find the breaking point
3. Monitor recovery behavior

### Step 4: Endurance Testing
1. Run sustained load for extended periods (2-24 hours)
2. Monitor for memory leaks
3. Check for gradual performance degradation

## 7. Key Metrics to Monitor

### Application Metrics
- Request latency (p50, p95, p99)
- Throughput (requests/second)
- Error rate
- Active sessions
- Thread pool utilization

### JVM Metrics
- Heap memory usage
- Non-heap memory usage
- GC frequency and duration
- Thread count
- Class loading

### Database Metrics
- Connection pool size/utilization
- Query execution time
- Lock wait time
- Deadlocks
- Cache hit ratio

### System Metrics
- CPU utilization
- Memory usage
- Disk I/O
- Network I/O
- Load average

## 8. Sample Performance Test Script

```bash
#!/bin/bash
# performance-test.sh

echo "Starting Spring Boot Performance Test"

# Start application
echo "Starting application..."
java -jar -Xms512m -Xmx2g target/your-app.jar &
APP_PID=$!

# Wait for application to start
sleep 30

echo "Running baseline test..."
curl -o /dev/null -s -w "Response time: %{time_total}s\n" http://localhost:8080/actuator/health

echo "Running load test with Artillery..."
artillery run artillery-config.yml

echo "Checking metrics..."
curl http://localhost:8080/actuator/metrics/http.server.requests

echo "Performance test completed. Check Grafana dashboard for detailed metrics."

# Cleanup
kill $APP_PID
```

## 9. Next Steps After Measurement

1. **Identify Bottlenecks**: Use the collected metrics to identify performance bottlenecks
2. **Database Optimization**: Optimize queries, add indexes, tune connection pools
3. **Caching**: Implement Redis/Hazelcast for frequently accessed data
4. **JVM Tuning**: Optimize garbage collection and memory settings
5. **Code Optimization**: Profile and optimize slow methods
6. **Load Balancing**: Implement horizontal scaling if needed

This comprehensive guide provides you with all the tools and steps needed to measure and improve your Spring Boot application's performance.