#!/bin/bash

# Spring Boot Performance Testing Script
# This script automates the performance testing process

set -e

# Configuration
APP_JAR="target/your-spring-boot-app.jar"
APP_PORT=8080
MONITORING_PORT=9090
GRAFANA_PORT=3000
TEST_DURATION=300
MAX_USERS=100

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    # Check if Java is installed
    if ! command -v java &> /dev/null; then
        log_error "Java is not installed. Please install Java 11 or higher."
        exit 1
    fi
    
    # Check if Docker is installed
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install Docker for monitoring stack."
        exit 1
    fi
    
    # Check if Artillery is installed
    if ! command -v artillery &> /dev/null; then
        log_warn "Artillery is not installed. Installing..."
        npm install -g artillery
    fi
    
    # Check if curl is installed
    if ! command -v curl &> /dev/null; then
        log_error "curl is not installed. Please install curl."
        exit 1
    fi
    
    log_info "Prerequisites check completed."
}

start_monitoring_stack() {
    log_info "Starting monitoring stack (Prometheus + Grafana)..."
    
    if [ -f "docker-compose-monitoring.yml" ]; then
        docker-compose -f docker-compose-monitoring.yml up -d
        log_info "Waiting for monitoring stack to be ready..."
        sleep 30
        
        # Check if Prometheus is accessible
        if curl -f http://localhost:$MONITORING_PORT/-/healthy &>/dev/null; then
            log_info "Prometheus is running at http://localhost:$MONITORING_PORT"
        else
            log_warn "Prometheus might not be ready yet"
        fi
        
        # Check if Grafana is accessible
        if curl -f http://localhost:$GRAFANA_PORT/api/health &>/dev/null; then
            log_info "Grafana is running at http://localhost:$GRAFANA_PORT (admin/admin)"
        else
            log_warn "Grafana might not be ready yet"
        fi
    else
        log_warn "docker-compose-monitoring.yml not found. Skipping monitoring stack."
    fi
}

start_spring_boot_app() {
    log_info "Starting Spring Boot application..."
    
    if [ ! -f "$APP_JAR" ]; then
        log_error "Spring Boot JAR not found at $APP_JAR"
        log_info "Please build your application first: ./gradlew bootJar or mvn package"
        exit 1
    fi
    
    # JVM arguments for performance monitoring
    JVM_ARGS="-Xms512m -Xmx2g -XX:+UseG1GC -XX:+PrintGCDetails -XX:+PrintGCTimeStamps -Xloggc:gc.log"
    JMX_ARGS="-Dcom.sun.management.jmxremote -Dcom.sun.management.jmxremote.port=9999 -Dcom.sun.management.jmxremote.authenticate=false -Dcom.sun.management.jmxremote.ssl=false"
    
    java $JVM_ARGS $JMX_ARGS -jar $APP_JAR &
    APP_PID=$!
    echo $APP_PID > app.pid
    
    log_info "Spring Boot application started with PID: $APP_PID"
    log_info "Waiting for application to be ready..."
    
    # Wait for application to start
    for i in {1..30}; do
        if curl -f http://localhost:$APP_PORT/actuator/health &>/dev/null; then
            log_info "Application is ready!"
            break
        fi
        sleep 2
        if [ $i -eq 30 ]; then
            log_error "Application failed to start within 60 seconds"
            cleanup
            exit 1
        fi
    done
}

run_baseline_test() {
    log_info "Running baseline performance test..."
    
    # Simple response time test
    RESPONSE_TIME=$(curl -o /dev/null -s -w "%{time_total}" http://localhost:$APP_PORT/actuator/health)
    log_info "Health endpoint response time: ${RESPONSE_TIME}s"
    
    # Test key endpoints
    if curl -f http://localhost:$APP_PORT/actuator/metrics &>/dev/null; then
        log_info "Metrics endpoint is accessible"
    else
        log_warn "Metrics endpoint is not accessible"
    fi
    
    if curl -f http://localhost:$APP_PORT/actuator/prometheus &>/dev/null; then
        log_info "Prometheus metrics endpoint is accessible"
    else
        log_warn "Prometheus metrics endpoint is not accessible"
    fi
}

run_load_test() {
    log_info "Running load test with Artillery..."
    
    if [ -f "artillery-load-test.yml" ]; then
        # Create results directory
        mkdir -p test-results
        
        # Run Artillery test
        artillery run artillery-load-test.yml --output test-results/artillery-report.json
        
        # Generate HTML report
        artillery report test-results/artillery-report.json --output test-results/artillery-report.html
        
        log_info "Load test completed. Report saved to test-results/artillery-report.html"
    else
        log_warn "artillery-load-test.yml not found. Running simple curl test..."
        
        # Simple concurrent test
        log_info "Running simple concurrent test with $MAX_USERS users..."
        for i in $(seq 1 $MAX_USERS); do
            curl -s http://localhost:$APP_PORT/actuator/health > /dev/null &
        done
        wait
        log_info "Simple concurrent test completed"
    fi
}

run_jvm_profiling() {
    log_info "Collecting JVM metrics..."
    
    # Create JVM metrics directory
    mkdir -p jvm-metrics
    
    # Collect JMX metrics using jcmd (if available)
    if command -v jcmd &> /dev/null && [ -f app.pid ]; then
        APP_PID=$(cat app.pid)
        
        # GC information
        jcmd $APP_PID GC.run_finalization > jvm-metrics/gc-info.txt 2>/dev/null || true
        
        # Memory usage
        jcmd $APP_PID VM.memory_summary > jvm-metrics/memory-summary.txt 2>/dev/null || true
        
        # Thread dump
        jcmd $APP_PID Thread.print > jvm-metrics/thread-dump.txt 2>/dev/null || true
        
        log_info "JVM metrics collected in jvm-metrics/ directory"
    else
        log_warn "jcmd not available or app PID not found. Skipping JVM profiling."
    fi
}

collect_metrics() {
    log_info "Collecting application metrics..."
    
    # Create metrics directory
    mkdir -p metrics
    
    # Collect Actuator metrics
    curl -s http://localhost:$APP_PORT/actuator/metrics > metrics/actuator-metrics.json
    curl -s http://localhost:$APP_PORT/actuator/metrics/jvm.memory.used > metrics/jvm-memory.json
    curl -s http://localhost:$APP_PORT/actuator/metrics/http.server.requests > metrics/http-requests.json
    curl -s http://localhost:$APP_PORT/actuator/metrics/system.cpu.usage > metrics/cpu-usage.json
    
    # Collect Prometheus metrics
    curl -s http://localhost:$APP_PORT/actuator/prometheus > metrics/prometheus-metrics.txt
    
    log_info "Metrics collected in metrics/ directory"
}

generate_report() {
    log_info "Generating performance report..."
    
    cat > performance-report.md << EOF
# Spring Boot Performance Test Report

## Test Configuration
- Application JAR: $APP_JAR
- Application Port: $APP_PORT
- Test Duration: $TEST_DURATION seconds
- Max Users: $MAX_USERS
- Date: $(date)

## Test Results

### Baseline Test
- Health endpoint response time: Available in logs

### Load Test Results
- Artillery report: test-results/artillery-report.html
- Detailed metrics: metrics/ directory

### JVM Metrics
- GC information: jvm-metrics/gc-info.txt
- Memory summary: jvm-metrics/memory-summary.txt
- Thread dump: jvm-metrics/thread-dump.txt

## Monitoring URLs
- Prometheus: http://localhost:$MONITORING_PORT
- Grafana: http://localhost:$GRAFANA_PORT (admin/admin)

## Files Generated
- GC logs: gc.log
- Application metrics: metrics/
- JVM metrics: jvm-metrics/
- Test results: test-results/

## Next Steps
1. Analyze the Artillery HTML report
2. Check Grafana dashboards for real-time metrics
3. Review GC logs for memory issues
4. Optimize based on identified bottlenecks
EOF

    log_info "Performance report generated: performance-report.md"
}

cleanup() {
    log_info "Cleaning up..."
    
    # Stop Spring Boot application
    if [ -f app.pid ]; then
        APP_PID=$(cat app.pid)
        if ps -p $APP_PID > /dev/null; then
            kill $APP_PID
            log_info "Spring Boot application stopped"
        fi
        rm -f app.pid
    fi
    
    # Stop monitoring stack (optional)
    if [ "$1" != "keep-monitoring" ]; then
        if [ -f "docker-compose-monitoring.yml" ]; then
            docker-compose -f docker-compose-monitoring.yml down
            log_info "Monitoring stack stopped"
        fi
    fi
}

# Main execution
main() {
    log_info "Starting Spring Boot Performance Testing"
    
    # Set trap for cleanup
    trap cleanup EXIT
    
    check_prerequisites
    start_monitoring_stack
    start_spring_boot_app
    
    sleep 10  # Allow application to warm up
    
    run_baseline_test
    run_load_test
    run_jvm_profiling
    collect_metrics
    generate_report
    
    log_info "Performance testing completed!"
    log_info "Check the following for results:"
    log_info "  - performance-report.md"
    log_info "  - test-results/artillery-report.html"
    log_info "  - Grafana dashboard: http://localhost:$GRAFANA_PORT"
    
    # Ask user if they want to keep monitoring stack running
    read -p "Keep monitoring stack running? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        cleanup keep-monitoring
        log_info "Monitoring stack is still running. Use 'docker-compose -f docker-compose-monitoring.yml down' to stop it."
    fi
}

# Run main function
main "$@"