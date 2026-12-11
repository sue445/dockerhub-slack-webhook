ARG RUBY_VERSION=4.0.10

FROM gcr.io/distroless/cc-debian13 AS runtime

FROM ruby:${RUBY_VERSION}-slim-trixie AS bundle

RUN apt-get update && \
    apt-get install -y gcc make && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY Gemfile Gemfile.lock /app/

RUN bundle config set --local jobs 2 && \
    bundle config set --global frozen 'true' && \
    bundle config set --local without 'development test' && \
    bundle install && \
    rm -rf /usr/local/bundle/cache/*.gem && \
    find /usr/local/bundle/gems/ -name "*.c" -delete && \
    find /usr/local/bundle/gems/ -name "*.o" -delete

# Collect shared libraries used by Ruby and native gems that distroless lacks.
RUN --mount=from=runtime,target=/distroless \
    mkdir -p /runtime-libs && \
    find /usr/local/bin /usr/local/lib /usr/local/bundle -type f \
      \( -name ruby -o -name '*.so' -o -name '*.so.*' \) \
      -exec ldd {} \; | awk '/=> \// { print $3 }' | sort -u | \
    while read -r library; do \
      if [ ! -e "/distroless${library}" ] && [ "${library#/usr/local/lib/}" = "$library" ]; then \
        cp -L "$library" /runtime-libs/ || exit 1; \
      fi; \
    done

FROM runtime

ENV RACK_ENV=production \
    GEM_HOME=/usr/local/bundle \
    BUNDLE_APP_CONFIG=/usr/local/bundle \
    BUNDLE_WITHOUT=development:test \
    LD_LIBRARY_PATH=/usr/local/lib:/usr/local/lib/runtime

WORKDIR /app

COPY --from=bundle /usr/local/bundle /usr/local/bundle
COPY --from=bundle /usr/local/bin/ruby /usr/local/bin/bundle /usr/local/bin/
COPY --from=bundle /usr/local/lib /usr/local/lib
COPY --from=bundle /runtime-libs /usr/local/lib/runtime

COPY . .

EXPOSE 8080

CMD ["/usr/local/bin/ruby", "/usr/local/bin/bundle", "exec", "puma", "-C", "config/puma.rb"]
