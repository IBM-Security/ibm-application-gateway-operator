# Copyright contributors to the IBM Application Gateway Operator project

# VERSION defines the project version for the bundle.
# Update this value when you upgrade the version of your project.
# To re-generate a bundle for another specific version without changing the standard setup, you can:
# - use the VERSION as arg of the bundle target (e.g make bundle VERSION=0.0.2)
# - use environment variables to overwrite this value (e.g export VERSION=0.0.2)
VERSION ?= 0.0.1

# CHANNELS define the bundle channels used in the bundle.
# Add a new line here if you would like to change its default config. (E.g CHANNELS = "candidate,fast,stable")
# To re-generate a bundle for other specific channels without changing the standard setup, you can:
# - use the CHANNELS as arg of the bundle target (e.g make bundle CHANNELS=candidate,fast,stable)
# - use environment variables to overwrite this value (e.g export CHANNELS="candidate,fast,stable")
CHANNELS="stable"

ifneq ($(origin CHANNELS), undefined)
BUNDLE_CHANNELS := --channels=$(CHANNELS)
endif

# DEFAULT_CHANNEL defines the default channel used in the bundle.
# Add a new line here if you would like to change its default config. (E.g DEFAULT_CHANNEL = "stable")
# To re-generate a bundle for any other default channel without changing the default setup, you can:
# - use the DEFAULT_CHANNEL as arg of the bundle target (e.g make bundle DEFAULT_CHANNEL=stable)
# - use environment variables to overwrite this value (e.g export DEFAULT_CHANNEL="stable")

DEFAULT_CHANNEL="stable"

ifneq ($(origin DEFAULT_CHANNEL), undefined)
BUNDLE_DEFAULT_CHANNEL := --default-channel=$(DEFAULT_CHANNEL)
endif
BUNDLE_METADATA_OPTS ?= $(BUNDLE_CHANNELS) $(BUNDLE_DEFAULT_CHANNEL)

# IMAGE_TAG_BASE defines the docker.io namespace and part of the image name for remote images.
# This variable is used to construct full image tags for bundle and catalog images.
#
# For example, running 'make bundle-build bundle-push catalog-build catalog-push' will build and push both
# icr.io/ibmappgateway/ibm-application-gateway-operator-bundle:$VERSION and icr.io/ibmappgateway/ibm-application-gateway-operator-catalog:$VERSION.
IMAGE_TAG_BASE ?= icr.io/ibmappgateway/ibm-application-gateway-operator

# BUNDLE_IMG defines the image:tag used for the bundle.
# You can use it as an arg. (E.g make bundle-build BUNDLE_IMG=<some-registry>/<project-name-bundle>:<tag>)
BUNDLE_IMG ?= $(IMAGE_TAG_BASE)-bundle:$(VERSION)

# Image URL to use all building/pushing image targets
IMG ?= $(IMAGE_TAG_BASE):$(VERSION)

# Produce CRDs that work back to Kubernetes 1.11 (no version conversion)
##CRD_OPTIONS ?= "crd:trivialVersions=true,preserveUnknownFields=false"
# ENVTEST_K8S_VERSION refers to the version of kubebuilder assets to be downloaded by envtest binary.
ENVTEST_K8S_VERSION = 1.22

# Get the currently used golang install path (in GOPATH/bin, unless GOBIN is set)
ifeq (,$(shell go env GOBIN))
GOBIN=$(shell go env GOPATH)/bin
else
GOBIN=$(shell go env GOBIN)
endif

# Setting SHELL to bash allows bash commands to be executed by recipes.
# This is a requirement for 'setup-envtest.sh' in the test target.
# Options are set to exit when a recipe line exits non-zero or a piped command fails.
SHELL = /usr/bin/env bash -o pipefail
.SHELLFLAGS = -ec

all: build

##@ General

# The help target prints out all targets with their descriptions organized
# beneath their categories. The categories are represented by '##@' and the
# target descriptions by '##'. The awk commands is responsible for reading the
# entire set of makefiles included in this invocation, looking for lines of the
# file as xyz: ## something, and then pretty-format the target and help. Then,
# if there's a line with ##@ something, that gets pretty-printed as a category.
# More info on the usage of ANSI control characters for terminal formatting:
# https://en.wikipedia.org/wiki/ANSI_escape_code#SGR_parameters
# More info on the awk command:
# http://linuxcommand.org/lc3_adv_awk.php

help: ## Display this help.
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} /^[a-zA-Z_0-9-]+:.*?##/ { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Development

manifests: controller-gen ## Generate WebhookConfiguration, ClusterRole and CustomResourceDefinition objects.
	$(CONTROLLER_GEN) rbac:roleName=manager-role crd webhook paths="./..." output:crd:artifacts:config=config/crd/bases

generate: controller-gen ## Generate code containing DeepCopy, DeepCopyInto, and DeepCopyObject method implementations.
	$(CONTROLLER_GEN) object:headerFile="hack/boilerplate.go.txt" paths="./..."

fmt: ## Run go fmt against code.
	go fmt ./...

vet: ## Run go vet against code.
	go vet ./...

test: manifests generate fmt vet envtest ## Run tests.
	KUBEBUILDER_ASSETS="$(shell $(ENVTEST) use $(ENVTEST_K8S_VERSION) -p path)" go test $(shell go list ./... | grep -v /test/e2e) -coverprofile cover.out

# Namespace defaults — override on the command line if needed.
NAMESPACE      ?= operators
TEST_NAMESPACE ?= ivia-e2e
# IAG container image injected into test CRs.  Override with a locally-loaded
# image when running in CI without access to icr.io.
IAG_IMAGE     ?= icr.io/ibmappgateway/ibm-application-gateway:latest
IAG_ALT_IMAGE ?= icr.io/ibmappgateway/ibm-application-gateway:26.6.0

# Optional test filter — e.g. make test-e2e RUN=TestSidecar
RUN ?=

.PHONY: test-e2e
test-e2e: ## Run e2e tests against the cluster in ~/.kube/config (operator must already be deployed).
	go test ./test/e2e/... -v -timeout 20m $(if $(RUN),-run '$(RUN)') \
	  -args \
	    -namespace=$(NAMESPACE) \
	    -test-namespace=$(TEST_NAMESPACE) \
	    -iag-image=$(IAG_IMAGE) \
	    -iag-alt-image=$(IAG_ALT_IMAGE)

.PHONY: test-e2e-olm
test-e2e-olm: ## Install operator via OLM, run e2e tests, then clean up.
	cd ../ibm-application-gateway-operator-tests && \
	  BUNDLE_IMG=$(BUNDLE_IMG) NAMESPACE=$(NAMESPACE) TEST_NAMESPACE=$(TEST_NAMESPACE) \
	  ./01-install.sh
	$(MAKE) test-e2e
	cd ../ibm-application-gateway-operator-tests && \
	  NAMESPACE=$(NAMESPACE) TEST_NAMESPACE=$(TEST_NAMESPACE) \
	  ./05-cleanup.sh

##@ Build

build: generate fmt vet ## Build manager binary.
	go build -o bin/manager cmd/main.go

run: manifests generate fmt vet ## Run a controller from your host.
	go run ./cmd/main.go

docker-build: test ## Build docker image with the manager.
	sed -i "s|--version--|$(VERSION)|g" Dockerfile
	docker build -t ${IMG} .

docker-push: ## Push docker image with the manager.
	docker push ${IMG}

##@ Deployment

install: manifests kustomize ## Install CRDs into the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/crd | kubectl apply -f -

uninstall: manifests kustomize ## Uninstall CRDs from the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/crd | kubectl delete -f -

deploy: manifests kustomize ## Deploy controller to the K8s cluster specified in ~/.kube/config.
	cd config/manager && $(KUSTOMIZE) edit set image controller=${IMG}
	$(KUSTOMIZE) build config/default | kubectl apply -f -

undeploy: ## Undeploy controller from the K8s cluster specified in ~/.kube/config.
	$(KUSTOMIZE) build config/default | kubectl delete -f -

# Set the semantic version to 0.0.0 if we are in development and using the
# latest or development tags.
ifeq ($(VERSION), latest)
SEMANTIC_VERSION = 0.0.0
else ifeq ($(VERSION), development)
SEMANTIC_VERSION = 0.0.0
else
SEMANTIC_VERSION = $(VERSION)
endif

##@ Build Dependencies

## Location to install dependencies to
LOCALBIN ?= $(shell pwd)/bin
$(LOCALBIN):
	mkdir -p $(LOCALBIN)

## Tool Binaries
KUSTOMIZE ?= $(LOCALBIN)/kustomize
CONTROLLER_GEN ?= $(LOCALBIN)/controller-gen
ENVTEST ?= $(LOCALBIN)/setup-envtest

## Tool Versions
KUSTOMIZE_VERSION ?= v3.8.7
CONTROLLER_TOOLS_VERSION ?= v0.16.4

KUSTOMIZE_INSTALL_SCRIPT ?= "https://raw.githubusercontent.com/kubernetes-sigs/kustomize/master/hack/install_kustomize.sh"
.PHONY: kustomize
kustomize: $(KUSTOMIZE) ## Download kustomize locally if necessary.
$(KUSTOMIZE): $(LOCALBIN)
	test -s $(LOCALBIN)/kustomize || { curl -Ss $(KUSTOMIZE_INSTALL_SCRIPT) | bash -s -- $(subst v,,$(KUSTOMIZE_VERSION)) $(LOCALBIN); }

.PHONY: controller-gen
controller-gen: $(CONTROLLER_GEN) ## Download controller-gen locally if necessary.
$(CONTROLLER_GEN): $(LOCALBIN)
	test -s $(LOCALBIN)/controller-gen || GOBIN=$(LOCALBIN) go install sigs.k8s.io/controller-tools/cmd/controller-gen@$(CONTROLLER_TOOLS_VERSION)

#TODO this version will need to be updated to @latest at some point when "they" decide
# that https://github.com/kubernetes-sigs/controller-runtime/issues/2720 actually should be fixed
.PHONY: envtest
envtest: $(ENVTEST) ## Download envtest-setup locally if necessary.
$(ENVTEST): $(LOCALBIN)
	test -s $(LOCALBIN)/setup-envtest || GOBIN=$(LOCALBIN) go install sigs.k8s.io/controller-runtime/tools/setup-envtest@release-0.16

# Unfortunately the kustomize command will cause some of the definitions
# which are required for the scorecard tests (e.g. 'owned.resources') to be
# removed from the CSV file.  We need to manually add these definitions back
# into the file using sed.
CSV_FILE = config/manifests/bases/ibm-application-gateway-operator.clusterserviceversion.yaml

.PHONY: bundle
bundle: manifests kustomize ## Generate bundle manifests and metadata, then validate generated files.
	operator-sdk generate kustomize manifests -q
	sed -i 's/displayName: IBMApplication Gateway/displayName: IBM Application Gateway/' $(CSV_FILE)
	grep -q 'resources:' $(CSV_FILE) || sed -i '/      version: v1/ r $(CSV_FILE).annotations' $(CSV_FILE)
	cd config/manager && $(KUSTOMIZE) edit set image controller=$(IMG)
	$(KUSTOMIZE) build config/manifests | sed "s|0000.0000.0000|$(SEMANTIC_VERSION)|g" | sed "s|--version--|$(VERSION)|g" | sed "s|--date--|`date`|g" | operator-sdk generate bundle -q --overwrite --version $(SEMANTIC_VERSION) $(BUNDLE_METADATA_OPTS)
	echo "  com.redhat.openshift.versions: \"v4.6\"" >> bundle/metadata/annotations.yaml
	operator-sdk bundle validate ./bundle

.PHONY: bundle-build
bundle-build: ## Build the bundle image.
	docker build -f bundle.Dockerfile -t $(BUNDLE_IMG) .

.PHONY: bundle-push
bundle-push: ## Push the bundle image.
	$(MAKE) docker-push IMG=$(BUNDLE_IMG)

.PHONY: bundle-zip
bundle-zip: ## zip up the bundle files.
	zip -r bundle.zip bundle

.PHONY: bundle-yaml
bundle-yaml: ## create the yaml file for the bundle.
	cd config/manager && $(KUSTOMIZE) edit set image controller=${IMG}
	$(KUSTOMIZE) build config/default > bundle.yaml

.PHONY: opm
OPM = ./bin/opm
opm: ## Download opm locally if necessary.
ifeq (,$(wildcard $(OPM)))
ifeq (,$(shell which opm 2>/dev/null))
	@{ \
	set -e ;\
	mkdir -p $(dir $(OPM)) ;\
	OS=$(shell go env GOOS) && ARCH=$(shell go env GOARCH) && \
	curl -sSLo $(OPM) https://github.com/operator-framework/operator-registry/releases/download/v1.15.1/$${OS}-$${ARCH}-opm ;\
	chmod +x $(OPM) ;\
	}
else
OPM = $(shell which opm)
endif
endif

# A comma-separated list of bundle images (e.g. make catalog-build BUNDLE_IMGS=example.com/operator-bundle:v0.1.0,example.com/operator-bundle:v0.2.0).
# These images MUST exist in a registry and be pull-able.
BUNDLE_IMGS ?= $(BUNDLE_IMG)

# The image tag given to the resulting catalog image (e.g. make catalog-build CATALOG_IMG=example.com/operator-catalog:v0.2.0).
ifeq ($(VERSION), latest)
CATALOG_IMG ?= $(IMAGE_TAG_BASE)-catalog:$(VERSION)
else ifeq ($(VERSION), development)
CATALOG_IMG ?= $(IMAGE_TAG_BASE)-catalog:$(VERSION)
else
CATALOG_IMG ?= $(IMAGE_TAG_BASE)-catalog:v$(VERSION)
endif

# Set CATALOG_BASE_IMG to an existing catalog image tag to add $BUNDLE_IMGS to that image.
ifneq ($(origin CATALOG_BASE_IMG), undefined)
FROM_INDEX_OPT := --from-index $(CATALOG_BASE_IMG)
endif

# Build a catalog image by adding bundle images to an empty catalog using the operator package manager tool, 'opm'.
# This recipe invokes 'opm' in 'semver' bundle add mode. For more information on add modes, see:
# https://github.com/operator-framework/community-operators/blob/7f1438c/docs/packaging-operator.md#updating-your-existing-operator
.PHONY: catalog-build
catalog-build: opm ## Build a catalog image.
	$(OPM) index add --container-tool docker --mode semver --tag $(CATALOG_IMG) --bundles $(BUNDLE_IMGS) $(FROM_INDEX_OPT)

# Push the catalog image.
.PHONY: catalog-push
catalog-push: ## Push a catalog image.
	$(MAKE) docker-push IMG=$(CATALOG_IMG)

# Build targets.
.PHONY: docker-all
docker-all: docker-build docker-push

.PHONY: bundle-all
bundle-all: bundle bundle-build bundle-push

.PHONY: catalog-all
catalog-all: catalog-build catalog-push

.PHONY: all
all: docker-all bundle-all catalog-all

.PHONY: catalog-run
catalog-run:
	sed "s|--catalog-img--|$(CATALOG_IMG)|g" test/catalog.yaml \
            | kubectl apply -f -
	kubectl get pods -n openshift-marketplace 
	kubectl get catalogsource -n openshift-marketplace
	kubectl get packagemanifest -n openshift-marketplace 

.PHONY: catalog-cleanup
catalog-cleanup:
	sed "s|--catalog-img--|$(CATALOG_IMG)|g" test/catalog.yaml \
            | kubectl delete -f -

.PHONY: certs
certs:
	test/certs/generate.sh
	mkdir -p /tmp/k8s-webhook-server/serving-certs
	cp test/certs/tls.* /tmp/k8s-webhook-server/serving-certs/

