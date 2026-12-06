package dev.devlab.core.model;

import java.time.Instant;

/**
 * A snapshot of a long-running operation. {@code labId} is null for jobs not tied to a lab. {@code
 * message} is a learner-friendly summary once the job is done.
 */
public record Job(
    String id,
    String labId,
    JobType type,
    JobStatus status,
    Instant startedAt,
    Instant finishedAt,
    String message) {}
